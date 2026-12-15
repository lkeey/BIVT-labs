package main

import (
	"context"
	"encoding/base64"
	"encoding/json"
	"io"
	"net/http"
	"os"
	"strings"
	"testing"
)

func TestFirestoreDocumentStorageRoundTrip(t *testing.T) {
	const documentsPath = "/v1/projects/demo-coursework/databases/(default)/documents/"
	var key string
	var document string
	client := &http.Client{Transport: roundTripFunc(func(r *http.Request) (*http.Response, error) {
		response := &http.Response{StatusCode: http.StatusOK, Body: io.NopCloser(strings.NewReader("{}"))}
		switch r.Method {
		case http.MethodPost:
			key = "documents/" + r.URL.Query().Get("documentId")
			if r.URL.Path != documentsPath+"documents" || !documentObjectKey.MatchString(key) ||
				r.URL.Query().Get("mask.fieldPaths") != "mimeType" || r.Header.Get("Content-Type") != "application/json" {
				t.Fatalf("unexpected Firestore insert: %s", r.URL)
			}
			var payload map[string]map[string]map[string]string
			body, err := io.ReadAll(r.Body)
			if err != nil {
				t.Fatal(err)
			}
			if err := json.Unmarshal(body, &payload); err != nil {
				t.Fatal(err)
			}
			if !strings.HasPrefix(payload["fields"]["data"]["bytesValue"], "iVBOR") ||
				payload["fields"]["mimeType"]["stringValue"] != "image/png" {
				t.Fatal("Firestore upload must use a bytesValue for actual PNG bytes")
			}
			document = string(body)
		case http.MethodGet:
			if r.URL.Path != documentsPath+key || r.URL.Query().Get("mask.fieldPaths") != "data" {
				t.Fatalf("unexpected Firestore download: %s", r.URL)
			}
			response.Body = io.NopCloser(strings.NewReader(document))
		case http.MethodDelete:
			if r.URL.Path != documentsPath+key {
				t.Fatalf("unexpected Firestore delete: %s", r.URL)
			}
			document = ""
		default:
			t.Fatalf("unexpected request: %s", r.Method)
		}
		return response, nil
	})}
	store := &firestoreDocumentStorage{documentsURL: "https://firestore.example" + documentsPath, client: client}
	testImageStorage(t, store)
	if document != "" {
		t.Fatal("document remained after deletion")
	}
	if _, err := store.upload(context.Background(), "application/pdf", make([]byte, store.maxFileBytes()+1)); err == nil {
		t.Fatal("oversized file accepted")
	}
}

func TestFirestoreDocumentStorageEmulator(t *testing.T) {
	store := firestoreEmulator(t)
	testImageStorage(t, store)

	req, err := http.NewRequest(http.MethodGet, store.documentsURL+"documents/00000000000000000000000000000001", nil)
	if err != nil {
		t.Fatal(err)
	}
	resp, err := store.client.Do(req)
	if err != nil {
		t.Fatal(err)
	}
	defer resp.Body.Close()
	if resp.StatusCode != http.StatusForbidden {
		t.Fatalf("direct unauthenticated Firestore read returned HTTP %d, want 403", resp.StatusCode)
	}
}

func firestoreEmulator(t *testing.T) *firestoreDocumentStorage {
	t.Helper()
	project := os.Getenv("COURSEWORK_FIRESTORE_TEST_PROJECT")
	if project == "" {
		t.Skip("set COURSEWORK_FIRESTORE_TEST_PROJECT to run against the local emulator")
	}
	if os.Getenv("FIRESTORE_EMULATOR_HOST") == "" || !strings.HasPrefix(project, "demo-") {
		t.Fatal("requires a loopback emulator and a demo- project")
	}
	store, err := newFirestoreDocumentStorage(context.Background(), project)
	if err != nil {
		t.Fatal(err)
	}
	return store
}

func TestFirestoreDocumentStorageReadsConsoleSample(t *testing.T) {
	const pdf = "%PDF-1.7\n%%EOF\n"
	for _, test := range []struct {
		name    string
		encoded string
		valid   bool
	}{
		{name: "standard Base64", encoded: base64.StdEncoding.EncodeToString([]byte(pdf)), valid: true},
		{name: "invalid Base64", encoded: "%%%"},
		{name: "oversized", encoded: base64.StdEncoding.EncodeToString(make([]byte, firestoreMaxFileBytes+1))},
	} {
		t.Run(test.name, func(t *testing.T) {
			client := &http.Client{Transport: roundTripFunc(func(r *http.Request) (*http.Response, error) {
				body, err := json.Marshal(firestoreDocument{Fields: map[string]firestoreDocumentValue{
					"data": {String: test.encoded},
				}})
				if err != nil {
					t.Fatal(err)
				}
				return &http.Response{StatusCode: http.StatusOK, Body: io.NopCloser(strings.NewReader(string(body)))}, nil
			})}
			store := &firestoreDocumentStorage{documentsURL: "https://firestore.example/", client: client}
			got, err := store.read(context.Background(), "documents/00000000000000000000000000000001")
			if test.valid && (err != nil || string(got) != pdf) {
				t.Fatalf("reading seeded PDF: %v", err)
			}
			if !test.valid && err == nil {
				t.Fatal("accepted invalid data")
			}
		})
	}
}
