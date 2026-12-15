package main

import (
	"archive/zip"
	"bytes"
	"context"
	"database/sql"
	"errors"
	"fmt"
	"image"
	_ "image/jpeg"
	_ "image/png"
	"io"
	"mime"
	"mime/multipart"
	"net/http"
	"path/filepath"
	"strings"
	"time"
	"unicode/utf16"

	"github.com/jackc/pgx/v5/pgconn"
	mssql "github.com/microsoft/go-mssqldb"
)

const hardMaxDocumentBytes int64 = 10 << 20

func documentSizeLimitText(maxBytes int64) string {
	if maxBytes%(1<<20) == 0 {
		return fmt.Sprintf("%d МиБ", maxBytes/(1<<20))
	}
	if maxBytes%(1<<10) == 0 {
		return fmt.Sprintf("%d КиБ", maxBytes/(1<<10))
	}
	return fmt.Sprintf("%d байт", maxBytes)
}

type documentInput struct {
	title    string
	fileName string
	mimeType string
	file     []byte
	text     *string
}

func readDocumentInput(w http.ResponseWriter, r *http.Request, maxTextBytes int64, maxFileBytes int64) (documentInput, bool) {
	mediaType, params, err := mime.ParseMediaType(r.Header.Get("Content-Type"))
	if err != nil {
		problem(w, http.StatusUnsupportedMediaType, "UNSUPPORTED_MEDIA", "Ожидается JSON или multipart/form-data")
		return documentInput{}, false
	}
	var input documentInput
	switch mediaType {
	case "application/json":
		var body struct {
			Title string `json:"title"`
			Text  string `json:"text"`
		}
		if !decodeJSON(w, r, &body, maxTextBytes+2048) {
			return documentInput{}, false
		}
		input.title = body.Title
		input.text = &body.Text
		input.mimeType = "text/plain"
	case "multipart/form-data":
		boundary := params["boundary"]
		if boundary == "" {
			problem(w, http.StatusBadRequest, "INVALID_MULTIPART", "Отсутствует граница формы")
			return documentInput{}, false
		}
		r.Body = http.MaxBytesReader(w, r.Body, maxFileBytes+65536)
		reader := multipart.NewReader(r.Body, boundary)
		seenFile, seenTitle := false, false
		for {
			part, err := reader.NextPart()
			if err == io.EOF {
				break
			}
			if err != nil {
				var tooLarge *http.MaxBytesError
				if errors.As(err, &tooLarge) {
					problem(w, http.StatusRequestEntityTooLarge, "DOCUMENT_TOO_LARGE", "Размер запроса превышает "+documentSizeLimitText(maxFileBytes))
					return documentInput{}, false
				}
				problem(w, http.StatusBadRequest, "INVALID_MULTIPART", "Некорректная форма")
				return documentInput{}, false
			}
			switch part.FormName() {
			case "title":
				if seenTitle || part.FileName() != "" {
					problem(w, http.StatusBadRequest, "INVALID_MULTIPART", "Поле title повторяется")
					return documentInput{}, false
				}
				seenTitle = true
				data, err := io.ReadAll(io.LimitReader(part, 1025))
				if err != nil || len(data) > 1024 {
					problem(w, http.StatusBadRequest, "INVALID_TITLE", "Название слишком длинное")
					return documentInput{}, false
				}
				input.title = string(data)
			case "file":
				if seenFile || part.FileName() == "" {
					problem(w, http.StatusBadRequest, "INVALID_MULTIPART", "Ожидается один файл")
					return documentInput{}, false
				}
				seenFile = true
				input.fileName = filepath.Base(strings.ReplaceAll(part.FileName(), "\\", "/"))
				input.file, err = io.ReadAll(io.LimitReader(part, maxFileBytes+1))
				if err != nil || int64(len(input.file)) > maxFileBytes {
					problem(w, http.StatusRequestEntityTooLarge, "DOCUMENT_TOO_LARGE", "Размер файла превышает "+documentSizeLimitText(maxFileBytes))
					return documentInput{}, false
				}
			default:
				problem(w, http.StatusBadRequest, "INVALID_MULTIPART", "Неизвестное поле формы")
				return documentInput{}, false
			}
		}
		if !seenTitle || !seenFile {
			problem(w, http.StatusBadRequest, "INVALID_MULTIPART", "Нужны title и file")
			return documentInput{}, false
		}
		extension := strings.ToLower(filepath.Ext(input.fileName))
		switch extension {
		case ".png", ".jpg", ".jpeg":
			expectedFormat := "jpeg"
			if extension == ".png" {
				expectedFormat = "png"
			}
			_, format, err := image.DecodeConfig(bytes.NewReader(input.file))
			if err != nil || format != expectedFormat {
				problem(w, http.StatusUnsupportedMediaType, "INVALID_IMAGE", "Содержимое не соответствует формату PNG или JPEG")
				return documentInput{}, false
			}
			input.mimeType = "image/" + format
		case ".pdf":
			if !bytes.HasPrefix(input.file, []byte("%PDF-")) {
				problem(w, http.StatusUnsupportedMediaType, "INVALID_PDF", "Файл не похож на PDF")
				return documentInput{}, false
			}
			input.mimeType = "application/pdf"
		case ".docx":
			if !isDOCX(input.file) {
				problem(w, http.StatusUnsupportedMediaType, "INVALID_DOCX", "Файл не похож на DOCX")
				return documentInput{}, false
			}
			input.mimeType = "application/vnd.openxmlformats-officedocument.wordprocessingml.document"
		default:
			problem(w, http.StatusUnsupportedMediaType, "UNSUPPORTED_MEDIA", "Поддерживаются PDF, DOCX, PNG и JPEG")
			return documentInput{}, false
		}
	default:
		problem(w, http.StatusUnsupportedMediaType, "UNSUPPORTED_MEDIA", "Ожидается JSON или multipart/form-data")
		return documentInput{}, false
	}
	if strings.TrimSpace(input.title) == "" || len(utf16.Encode([]rune(input.title))) > 250 {
		problem(w, http.StatusBadRequest, "INVALID_TITLE", "Название обязательно и не длиннее 250 символов")
		return documentInput{}, false
	}
	if len(utf16.Encode([]rune(input.fileName))) > 260 {
		problem(w, http.StatusBadRequest, "INVALID_FILENAME", "Имя файла не должно превышать 260 символов")
		return documentInput{}, false
	}
	if input.text != nil {
		if strings.TrimSpace(*input.text) == "" {
			problem(w, http.StatusBadRequest, "INVALID_TEXT", "Текст документа не может быть пустым")
			return documentInput{}, false
		}
		if int64(2*len(utf16.Encode([]rune(*input.text)))) > maxTextBytes {
			problem(w, http.StatusRequestEntityTooLarge, "DOCUMENT_TOO_LARGE", "Текст длиннее "+documentSizeLimitText(maxTextBytes)+" в UTF-16")
			return documentInput{}, false
		}
	}
	return input, true
}

func isDOCX(data []byte) bool {
	reader, err := zip.NewReader(bytes.NewReader(data), int64(len(data)))
	if err != nil {
		return false
	}
	hasContentTypes, hasDocument := false, false
	for _, f := range reader.File {
		if f.Name == "[Content_Types].xml" {
			hasContentTypes = true
		}
		if f.Name == "word/document.xml" {
			hasDocument = true
		}
	}
	return hasContentTypes && hasDocument
}

func (s *server) createDocument(w http.ResponseWriter, r *http.Request, p principal) {
	communityID, ok := pathID(w, r, "communityId")
	if !ok {
		return
	}
	s.saveDocument(w, r, p, communityID, nil)
}

func (s *server) createDocumentVersion(w http.ResponseWriter, r *http.Request, p principal) {
	id, ok := pathID(w, r, "documentId")
	if !ok {
		return
	}
	item, _, err := scanDocument(func(dest ...any) error {
		return s.db.QueryRowContext(r.Context(), "social.usp_GetDocument",
			sql.Named("UserID", p.userID), sql.Named("DocumentID", id)).Scan(dest...)
	})
	if err != nil {
		s.sqlProblem(w, err)
		return
	}
	communityID, err := parsePositiveID(item.CommunityID)
	if err != nil {
		s.sqlProblem(w, err)
		return
	}
	s.saveDocument(w, r, p, communityID, &id)
}

func (s *server) saveDocument(w http.ResponseWriter, r *http.Request, p principal, communityID int64, existingContentID *int64) {
	maxFileBytes := s.maxDocumentBytes
	if s.documentStorage != nil && !s.db.isPostgres() {
		maxFileBytes = min(maxFileBytes, s.documentStorage.maxFileBytes())
	}
	input, ok := readDocumentInput(w, r, s.maxDocumentBytes, maxFileBytes)
	if !ok {
		return
	}
	var plainText any
	if input.text != nil {
		plainText = *input.text
	}
	var fileBytes any
	if len(input.file) > 0 {
		fileBytes = input.file
	}
	args := []any{
		sql.Named("AuthorUserID", p.userID), sql.Named("CommunityID", communityID),
		sql.Named("ContentID", existingContentID),
		sql.Named("Title", input.title), sql.Named("FileName", input.fileName),
		sql.Named("MimeType", mssql.VarChar(input.mimeType)),
	}
	var objectKey string
	if s.db.isPostgres() && strings.HasPrefix(input.mimeType, "image/") {
		problem(w, http.StatusUnsupportedMediaType, "UNSUPPORTED_MEDIA", "Изображения доступны в версии на SQL Server")
		return
	}
	if len(input.file) > 0 && !s.db.isPostgres() {
		var ok bool
		objectKey, ok = s.uploadDocumentFile(w, r, p, communityID, existingContentID, input)
		if !ok {
			return
		}
		fileBytes = nil
	}
	args = append(args, sql.Named("FileBytes", fileBytes), sql.Named("PlainText", plainText))
	if objectKey != "" {
		args = append(args, sql.Named("StorageObjectKey", mssql.VarChar(objectKey)))
	}
	var contentID, versionID int64
	err := s.db.QueryRowContext(r.Context(), "social.usp_SaveDocumentVersion", args...).Scan(&contentID, &versionID)
	if err != nil {
		if objectKey != "" && documentSaveRejected(err) {
			ctx, cancel := context.WithTimeout(context.WithoutCancel(r.Context()), 5*time.Second)
			defer cancel()
			if s.documentStorage.remove(ctx, objectKey) != nil {
				s.logger.Warn("failed to remove file after rejected document save")
			}
		}
		s.sqlProblem(w, err)
		return
	}
	writeJSON(w, http.StatusCreated, map[string]string{
		"contentId": idString(contentID), "documentVersionId": idString(versionID),
		"processingStatus": "READY",
	})
}

func (s *server) uploadDocumentFile(w http.ResponseWriter, r *http.Request, p principal,
	communityID int64, contentID *int64, input documentInput) (string, bool) {
	if s.documentStorage == nil {
		problem(w, http.StatusServiceUnavailable, "DOCUMENT_STORAGE_UNAVAILABLE", "Загрузка файлов сейчас недоступна")
		return "", false
	}
	var allowed bool
	err := s.db.QueryRowContext(r.Context(), "social.usp_CheckDocumentUpload",
		sql.Named("AuthorUserID", p.userID), sql.Named("CommunityID", communityID),
		sql.Named("ContentID", contentID)).Scan(&allowed)
	if errors.Is(err, sql.ErrNoRows) || (err == nil && !allowed) {
		problem(w, http.StatusForbidden, "FORBIDDEN", "Нет права сохранить документ в этом сообществе")
		return "", false
	}
	if err != nil {
		s.sqlProblem(w, err)
		return "", false
	}
	key, err := s.documentStorage.upload(r.Context(), input.mimeType, input.file)
	if err != nil {
		problem(w, http.StatusServiceUnavailable, "DOCUMENT_STORAGE_UNAVAILABLE", "Не удалось сохранить файл")
		return "", false
	}
	return key, true
}

// Keep the object if the database response was lost after a possible COMMIT.
func documentSaveRejected(err error) bool {
	var pgError *pgconn.PgError
	if errors.As(err, &pgError) {
		switch pgError.Code {
		case "42501", "22023", "23505", "23514", "40001", "40P01":
			return true
		}
	}
	var numbered interface{ SQLErrorNumber() int32 }
	if errors.As(err, &numbered) {
		switch numbered.SQLErrorNumber() {
		case 547, 1205, 2601, 2627, 51007, 51008, 51009, 51010, 51011, 51019:
			return true
		}
	}
	return false
}

func (s *server) getDocumentFile(w http.ResponseWriter, r *http.Request, p principal) {
	id, ok := pathID(w, r, "documentId")
	if !ok {
		return
	}
	var versionID int64
	var sizeBytes sql.NullInt64
	var name, objectKey sql.NullString
	var mimeType string
	var digest, fileBytes []byte
	var plainText sql.NullString
	fields := []any{&versionID, &name, &mimeType, &sizeBytes, &digest, &fileBytes, &plainText}
	if !s.db.isPostgres() {
		fields = append(fields, &objectKey)
	}
	err := s.db.QueryRowContext(r.Context(), "social.usp_GetDocumentFile",
		sql.Named("UserID", p.userID), sql.Named("ContentID", id),
	).Scan(fields...)
	if err != nil {
		s.sqlProblem(w, err)
		return
	}
	var body []byte
	var extension string
	switch mimeType {
	case "text/plain":
		if !plainText.Valid {
			problem(w, http.StatusNotFound, "NOT_FOUND", "Файл недоступен")
			return
		}
		body = []byte(plainText.String)
		mimeType = "text/plain; charset=utf-8"
		extension = ".txt"
	case "application/pdf":
		body = fileBytes
		extension = ".pdf"
	case "application/vnd.openxmlformats-officedocument.wordprocessingml.document":
		body = fileBytes
		extension = ".docx"
	case "image/png", "image/jpeg":
		extension = ".png"
		if mimeType == "image/jpeg" {
			extension = ".jpg"
		}
	default:
		problem(w, http.StatusNotFound, "NOT_FOUND", "Файл недоступен")
		return
	}
	if objectKey.Valid {
		if s.documentStorage == nil {
			problem(w, http.StatusServiceUnavailable, "DOCUMENT_STORAGE_UNAVAILABLE", "Хранилище файлов сейчас недоступно")
			return
		}
		body, err = s.documentStorage.read(r.Context(), objectKey.String)
		if err != nil {
			problem(w, http.StatusServiceUnavailable, "DOCUMENT_STORAGE_UNAVAILABLE", "Не удалось получить файл")
			return
		}
	}
	if len(body) == 0 {
		problem(w, http.StatusNotFound, "NOT_FOUND", "Файл недоступен")
		return
	}
	w.Header().Set("Content-Type", mimeType)
	w.Header().Set("X-Content-Type-Options", "nosniff")
	w.Header().Set("Content-Disposition", `attachment; filename="document-`+idString(id)+extension+`"`)
	w.Header().Set("Cache-Control", "no-store")
	w.WriteHeader(http.StatusOK)
	_, _ = w.Write(body)
}
