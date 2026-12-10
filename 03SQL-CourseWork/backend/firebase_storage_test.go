package main

import (
	"bytes"
	"context"
	"database/sql"
	"encoding/json"
	"image"
	"image/png"
	"io"
	"log/slog"
	"mime/multipart"
	"net/http"
	"net/http/httptest"
	"net/url"
	"os"
	"strings"
	"testing"
	"time"
)

func TestFirebaseImageStorageRoundTrip(t *testing.T) {
	var objectPath string
	var object []byte
	client := &http.Client{Transport: roundTripFunc(func(r *http.Request) (*http.Response, error) {
		response := &http.Response{StatusCode: http.StatusOK, Body: io.NopCloser(strings.NewReader(""))}
		switch r.Method {
		case http.MethodPost:
			key := r.URL.Query().Get("name")
			if r.URL.Path != "/upload/storage/v1/b/coursework-test.appspot.com/o" ||
				r.URL.Query().Get("ifGenerationMatch") != "0" ||
				r.Header.Get("Content-Type") != "image/png" || !documentObjectKey.MatchString(key) {
				t.Fatalf("unexpected object insertion: %s", r.URL)
			}
			objectPath = "/storage/v1/b/coursework-test.appspot.com/o/" + key
			var err error
			object, err = io.ReadAll(r.Body)
			if err != nil {
				t.Fatal(err)
			}
		case http.MethodGet:
			if r.URL.Path != objectPath || !strings.Contains(r.URL.EscapedPath(), "documents%2F") ||
				r.URL.Query().Get("alt") != "media" {
				t.Fatalf("unexpected object download: %s", r.URL)
			}
			response.Body = io.NopCloser(bytes.NewReader(object))
		case http.MethodDelete:
			if r.URL.Path != objectPath {
				t.Fatalf("unexpected object deletion: %s", r.URL)
			}
			object = nil
			response.StatusCode = http.StatusNoContent
		default:
			t.Fatalf("unexpected request: %s", r.Method)
		}
		return response, nil
	})}
	store := &firebaseDocumentStorage{bucket: "coursework-test.appspot.com", base: "https://storage.example", client: client}
	testImageStorage(t, store)
	if object != nil {
		t.Fatal("object remained after delete")
	}
}

func TestFirebaseStorageEmulator(t *testing.T) {
	if os.Getenv("COURSEWORK_STORAGE_TEST_BUCKET") == "" {
		t.Skip("set COURSEWORK_STORAGE_TEST_BUCKET to run against the local emulator")
	}
	testImageStorage(t, storageEmulator(t))
}

func storageEmulator(t *testing.T) *firebaseDocumentStorage {
	t.Helper()
	bucket := os.Getenv("COURSEWORK_STORAGE_TEST_BUCKET")
	if os.Getenv("STORAGE_EMULATOR_HOST") == "" || !strings.HasPrefix(bucket, "demo-") {
		t.Fatal("requires a loopback emulator and a demo- bucket")
	}
	store, err := newFirebaseDocumentStorage(context.Background(), bucket)
	if err != nil {
		t.Fatal(err)
	}
	return store
}

func testImageStorage(t *testing.T, store documentFileStorage) {
	t.Helper()
	ctx := context.Background()
	var data bytes.Buffer
	if err := png.Encode(&data, image.NewRGBA(image.Rect(0, 0, 1, 1))); err != nil {
		t.Fatal(err)
	}
	key, err := store.upload(ctx, "image/png", data.Bytes())
	if err != nil {
		t.Fatal(err)
	}
	defer func() {
		if err := store.remove(ctx, key); err != nil {
			t.Error(err)
		}
	}()
	got, err := store.read(ctx, key)
	if err != nil || !bytes.Equal(got, data.Bytes()) {
		t.Fatalf("reading stored image: %v", err)
	}
}

func TestFirebaseDocumentHandlersWithSQLServer(t *testing.T) {
	dsn := os.Getenv("COURSEWORK_STORAGE_TEST_SQLSERVER_DSN")
	if dsn == "" {
		t.Skip("set COURSEWORK_STORAGE_TEST_SQLSERVER_DSN for the disposable SQL Server integration test")
	}
	endpoint, err := url.Parse(dsn)
	if err != nil || endpoint.Scheme != "sqlserver" {
		t.Fatal("expected a sqlserver:// DSN for the disposable database")
	}
	switch endpoint.Hostname() {
	case "localhost", "127.0.0.1", "::1":
	default:
		t.Fatal("requires a loopback SQL Server endpoint")
	}
	t.Run("Cloud Storage", func(t *testing.T) {
		testDocumentHandlersWithSQLServer(t, dsn, storageEmulator(t))
	})
	t.Run("Cloud Firestore", func(t *testing.T) {
		testDocumentHandlersWithSQLServer(t, dsn, firestoreEmulator(t))
	})
}

func testDocumentHandlersWithSQLServer(t *testing.T, dsn string, storage documentFileStorage) {
	t.Helper()
	db, err := sql.Open("sqlserver", dsn)
	if err != nil {
		t.Fatal("could not initialize SQL Server connection")
	}
	t.Cleanup(func() { _ = db.Close() })
	ctx, cancel := context.WithTimeout(context.Background(), 45*time.Second)
	defer cancel()
	var databaseName string
	if err := db.QueryRowContext(ctx, "SELECT DB_NAME()").Scan(&databaseName); err != nil {
		t.Fatal(err)
	}
	if databaseName != "CourseworkTest" {
		t.Fatal("requires a disposable database named CourseworkTest")
	}
	newUser := func() int64 {
		t.Helper()
		var userID int64
		err := db.QueryRowContext(ctx, `
SET NOCOUNT ON;
DECLARE @Name nvarchar(80) = CONCAT(N'storage-tester-', CONVERT(nvarchar(36), NEWID()));
INSERT INTO auth.UserAccount (Login, EmailNormalized) VALUES (@Name, CONCAT(@Name, N'@example.invalid'));
SELECT CONVERT(bigint, SCOPE_IDENTITY());`).Scan(&userID)
		if err != nil {
			t.Fatal(err)
		}
		return userID
	}
	author, outsider := newUser(), newUser()
	var communityID int64
	err = db.QueryRowContext(ctx, `
SET NOCOUNT ON;
DECLARE @Slug nvarchar(100) = CONCAT(N'storage-test-', LOWER(CONVERT(nvarchar(36), NEWID())));
INSERT INTO social.Community (OwnerUserID, Slug, CommunityName, Visibility)
VALUES (@OwnerUserID, @Slug, N'Storage integration test', 'PRIVATE');
SELECT CONVERT(bigint, SCOPE_IDENTITY());`, sql.Named("OwnerUserID", author)).Scan(&communityID)
	if err != nil {
		t.Fatal(err)
	}
	s := &server{
		db:               &appDB{DB: db},
		logger:           slog.New(slog.NewTextHandler(io.Discard, nil)),
		maxDocumentBytes: hardMaxDocumentBytes,
		documentStorage:  storage,
	}
	// This exercises the real upload and download handlers after authentication.
	pdf := []byte("%PDF-1.7\n% disposable storage fixture\n%%EOF\n")
	var multipartBody bytes.Buffer
	writer := multipart.NewWriter(&multipartBody)
	if err := writer.WriteField("title", "Storage test"); err != nil {
		t.Fatal(err)
	}
	file, err := writer.CreateFormFile("file", "storage-test.pdf")
	if err != nil {
		t.Fatal(err)
	}
	if _, err := file.Write(pdf); err != nil {
		t.Fatal(err)
	}
	if err := writer.Close(); err != nil {
		t.Fatal(err)
	}
	upload := httptest.NewRequest(http.MethodPost, "/api/v1/communities/"+idString(communityID)+"/documents", &multipartBody).WithContext(ctx)
	upload.Header.Set("Content-Type", writer.FormDataContentType())
	uploadResponse := httptest.NewRecorder()
	s.saveDocument(uploadResponse, upload, principal{userID: author}, communityID, nil)
	if uploadResponse.Code != http.StatusCreated {
		t.Fatalf("upload returned HTTP %d: %s", uploadResponse.Code, uploadResponse.Body.String())
	}
	var saved struct {
		ContentID string `json:"contentId"`
		VersionID string `json:"documentVersionId"`
	}
	if err := json.Unmarshal(uploadResponse.Body.Bytes(), &saved); err != nil {
		t.Fatal(err)
	}
	contentID, err := parsePositiveID(saved.ContentID)
	if err != nil {
		t.Fatal(err)
	}
	versionID, err := parsePositiveID(saved.VersionID)
	if err != nil {
		t.Fatal(err)
	}
	var objectKey string
	var hasOnlyObjectKey bool
	err = db.QueryRowContext(ctx, `
SELECT StorageObjectKey,
       CONVERT(bit, CASE WHEN FileBytes IS NULL AND PlainText IS NULL THEN 1 ELSE 0 END)
FROM social.DocumentVersion
WHERE DocumentVersionID = @VersionID AND ContentID = @ContentID`,
		sql.Named("VersionID", versionID), sql.Named("ContentID", contentID)).Scan(&objectKey, &hasOnlyObjectKey)
	if err != nil || !hasOnlyObjectKey || !documentObjectKey.MatchString(objectKey) {
		t.Fatalf("SQL Server did not store only a valid Firebase object key: %v", err)
	}
	t.Cleanup(func() {
		cleanup, stop := context.WithTimeout(context.Background(), 5*time.Second)
		defer stop()
		if err := storage.remove(cleanup, objectKey); err != nil {
			t.Error(err)
		}
	})

	download := func(userID int64) *httptest.ResponseRecorder {
		request := httptest.NewRequest(http.MethodGet, "/api/v1/documents/"+saved.ContentID+"/file", nil).WithContext(ctx)
		request.SetPathValue("documentId", saved.ContentID)
		response := httptest.NewRecorder()
		s.getDocumentFile(response, request, principal{userID: userID})
		return response
	}
	response := download(author)
	if response.Code != http.StatusOK || response.Header().Get("Content-Type") != "application/pdf" || !bytes.Equal(response.Body.Bytes(), pdf) {
		t.Fatalf("authorized download did not return the original PDF from the file store: HTTP %d", response.Code)
	}
	if response := download(outsider); response.Code != http.StatusNotFound {
		t.Fatalf("private document was not hidden from a nonmember: HTTP %d", response.Code)
	}
	t.Log("SQL Server stores only the key. The file store returned matching PDF bytes for the author; a nonmember was denied.")
}
