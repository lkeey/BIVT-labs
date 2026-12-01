package main

import (
	"bytes"
	"context"
	"image"
	"image/png"
	"io"
	"net/http"
	"os"
	"strings"
	"testing"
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
				r.Header.Get("Content-Type") != "image/png" || !imageObjectKey.MatchString(key) {
				t.Fatalf("unexpected object insertion: %s", r.URL)
			}
			objectPath = "/storage/v1/b/coursework-test.appspot.com/o/" + key
			var err error
			object, err = io.ReadAll(r.Body)
			if err != nil {
				t.Fatal(err)
			}
		case http.MethodGet:
			if r.URL.Path != objectPath || !strings.Contains(r.URL.EscapedPath(), "images%2F") ||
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
	store := &firebaseImageStorage{bucket: "coursework-test.appspot.com", base: "https://storage.example", client: client}
	testImageStorage(t, store)
	if object != nil {
		t.Fatal("object remained after delete")
	}
}

func TestFirebaseStorageEmulator(t *testing.T) {
	bucket := os.Getenv("COURSEWORK_STORAGE_TEST_BUCKET")
	if bucket == "" {
		t.Skip("set COURSEWORK_STORAGE_TEST_BUCKET to run against the local emulator")
	}
	if os.Getenv("STORAGE_EMULATOR_HOST") == "" || !strings.HasPrefix(bucket, "demo-") {
		t.Fatal("requires a loopback emulator and a demo- bucket")
	}
	store, err := newFirebaseImageStorage(context.Background(), bucket)
	if err != nil {
		t.Fatal(err)
	}
	testImageStorage(t, store)
}

func testImageStorage(t *testing.T, store *firebaseImageStorage) {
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
