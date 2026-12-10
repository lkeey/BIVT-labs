package main

import (
	"bytes"
	"context"
	"encoding/base64"
	"encoding/json"
	"fmt"
	"io"
	"net/http"
	"net/url"
	"regexp"
	"strings"
)

const (
	firestoreEndpoint      = "https://firestore.googleapis.com"
	firestoreScope         = "https://www.googleapis.com/auth/datastore"
	firestoreMaxFileBytes  = 900 * 1024
	firestoreResponseSlack = 8192
)

var firestoreProjectID = regexp.MustCompile(`^[a-z][a-z0-9-]{4,28}[a-z0-9]$`)

type firestoreDocumentStorage struct {
	documentsURL string
	client       *http.Client
	emulator     bool
}

type firestoreDocumentValue struct {
	Bytes  []byte `json:"bytesValue,omitempty"`
	String string `json:"stringValue,omitempty"`
}

type firestoreDocument struct {
	Fields map[string]firestoreDocumentValue `json:"fields"`
}

func newFirestoreDocumentStorage(ctx context.Context, project string) (*firestoreDocumentStorage, error) {
	if !firestoreProjectID.MatchString(project) {
		return nil, fmt.Errorf("invalid Firestore project ID")
	}
	base, client, err := newDocumentStorageClient(ctx, firestoreEndpoint, "FIRESTORE_EMULATOR_HOST", firestoreScope)
	if err != nil {
		return nil, err
	}
	return &firestoreDocumentStorage{
		documentsURL: base + "/v1/projects/" + project + "/databases/(default)/documents/",
		client:       client,
		emulator:     base != firestoreEndpoint,
	}, nil
}

func (*firestoreDocumentStorage) maxFileBytes() int64 { return firestoreMaxFileBytes }

func (s *firestoreDocumentStorage) upload(ctx context.Context, contentType string, data []byte) (string, error) {
	if len(data) == 0 || len(data) > firestoreMaxFileBytes {
		return "", fmt.Errorf("file outside Firestore size limit")
	}
	key := newDocumentObjectKey()
	query := url.Values{
		"documentId":      {key[len("documents/"):]},
		"mask.fieldPaths": {"mimeType"},
	}
	body, err := json.Marshal(firestoreDocument{Fields: map[string]firestoreDocumentValue{
		"data":     {Bytes: data},
		"mimeType": {String: contentType},
	}})
	if err != nil {
		return "", err
	}
	resp, err := s.request(ctx, http.MethodPost, s.documentsURL+"documents?"+query.Encode(), bytes.NewReader(body))
	if err != nil {
		return "", err
	}
	defer resp.Body.Close()
	if resp.StatusCode != http.StatusOK && resp.StatusCode != http.StatusCreated {
		return "", fmt.Errorf("Firestore upload returned HTTP %d", resp.StatusCode)
	}
	_, _ = io.Copy(io.Discard, io.LimitReader(resp.Body, firestoreResponseSlack))
	return key, nil
}

func (s *firestoreDocumentStorage) read(ctx context.Context, key string) ([]byte, error) {
	if !documentObjectKey.MatchString(key) {
		return nil, fmt.Errorf("invalid document object key")
	}
	resp, err := s.request(ctx, http.MethodGet, s.documentsURL+key+"?mask.fieldPaths=data", nil)
	if err != nil {
		return nil, err
	}
	defer resp.Body.Close()
	if resp.StatusCode != http.StatusOK {
		return nil, fmt.Errorf("Firestore read returned HTTP %d", resp.StatusCode)
	}
	responseLimit := int64(base64.StdEncoding.EncodedLen(firestoreMaxFileBytes) + firestoreResponseSlack)
	body, err := io.ReadAll(io.LimitReader(resp.Body, responseLimit+1))
	if err != nil || int64(len(body)) > responseLimit {
		return nil, fmt.Errorf("Firestore document response could not be read")
	}
	var document firestoreDocument
	if err := json.Unmarshal(body, &document); err != nil {
		return nil, fmt.Errorf("invalid Firestore document response")
	}
	value := document.Fields["data"]
	data := value.Bytes
	if len(data) == 0 && value.String != "" {
		// The Firestore console can seed a demo file as standard Base64 text.
		if len(value.String) > base64.StdEncoding.EncodedLen(firestoreMaxFileBytes) || strings.ContainsAny(value.String, "\r\n") {
			return nil, fmt.Errorf("invalid Firestore document bytes")
		}
		data, err = base64.StdEncoding.Strict().DecodeString(value.String)
		if err != nil {
			return nil, fmt.Errorf("invalid Firestore document bytes")
		}
	}
	if len(data) == 0 || len(data) > firestoreMaxFileBytes {
		return nil, fmt.Errorf("invalid Firestore document bytes")
	}
	return data, nil
}

func (s *firestoreDocumentStorage) remove(ctx context.Context, key string) error {
	if !documentObjectKey.MatchString(key) {
		return fmt.Errorf("invalid document object key")
	}
	resp, err := s.request(ctx, http.MethodDelete, s.documentsURL+key, nil)
	if err != nil {
		return err
	}
	defer resp.Body.Close()
	if resp.StatusCode != http.StatusOK && resp.StatusCode != http.StatusNoContent && resp.StatusCode != http.StatusNotFound {
		return fmt.Errorf("Firestore delete returned HTTP %d", resp.StatusCode)
	}
	return nil
}

func (s *firestoreDocumentStorage) request(ctx context.Context, method, endpoint string, body io.Reader) (*http.Response, error) {
	req, err := http.NewRequestWithContext(ctx, method, endpoint, body)
	if err != nil {
		return nil, err
	}
	if body != nil {
		req.Header.Set("Content-Type", "application/json")
	}
	if s.emulator {
		req.Header.Set("Authorization", "Bearer owner")
	}
	return s.client.Do(req)
}
