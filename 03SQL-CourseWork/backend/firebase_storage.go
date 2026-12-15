package main

import (
	"bytes"
	"context"
	"crypto/rand"
	"encoding/hex"
	"fmt"
	"io"
	"net"
	"net/http"
	"net/url"
	"os"
	"regexp"
	"strings"
	"time"

	"golang.org/x/oauth2/google"
)

const storageScope = "https://www.googleapis.com/auth/devstorage.read_write"

var documentObjectKey = regexp.MustCompile(`^documents/[0-9a-f]{32}$`)
var storageBucketName = regexp.MustCompile(`^[a-z0-9][a-z0-9._-]{1,220}[a-z0-9]$`)

type documentFileStorage interface {
	upload(ctx context.Context, contentType string, data []byte) (string, error)
	read(ctx context.Context, key string) ([]byte, error)
	remove(ctx context.Context, key string) error
	maxFileBytes() int64
}

type firebaseDocumentStorage struct {
	bucket string
	base   string
	client *http.Client
}

func newFirebaseDocumentStorage(ctx context.Context, bucket string) (*firebaseDocumentStorage, error) {
	if !storageBucketName.MatchString(bucket) {
		return nil, fmt.Errorf("invalid Firebase Storage bucket name")
	}
	base, client, err := newDocumentStorageClient(ctx, "https://storage.googleapis.com", "STORAGE_EMULATOR_HOST", storageScope)
	if err != nil {
		return nil, err
	}
	return &firebaseDocumentStorage{bucket: bucket, base: base, client: client}, nil
}

func newDocumentStorageClient(ctx context.Context, base string, emulatorEnv string, scope string) (string, *http.Client, error) {
	var client *http.Client
	if emulator := os.Getenv(emulatorEnv); emulator != "" {
		if !strings.Contains(emulator, "://") {
			emulator = "http://" + emulator
		}
		endpoint, err := url.Parse(emulator)
		if err != nil || endpoint.Scheme != "http" || endpoint.User != nil ||
			endpoint.Port() == "" || (endpoint.Path != "" && endpoint.Path != "/") ||
			endpoint.RawQuery != "" || endpoint.ForceQuery || endpoint.Fragment != "" {
			return "", nil, fmt.Errorf("%s must be a loopback HTTP address with a port", emulatorEnv)
		}
		host := endpoint.Hostname()
		if ip := net.ParseIP(host); host != "localhost" && (ip == nil || !ip.IsLoopback()) {
			return "", nil, fmt.Errorf("%s must use a loopback host", emulatorEnv)
		}
		base = "http://" + endpoint.Host
		client = &http.Client{}
	} else {
		var err error
		client, err = google.DefaultClient(ctx, scope)
		if err != nil {
			return "", nil, fmt.Errorf("Google application credentials unavailable")
		}
	}
	client.Timeout = 20 * time.Second
	client.CheckRedirect = func(*http.Request, []*http.Request) error { return http.ErrUseLastResponse }
	return base, client, nil
}

func newDocumentObjectKey() string {
	var random [16]byte
	_, _ = rand.Read(random[:])
	return "documents/" + hex.EncodeToString(random[:])
}

func (s *firebaseDocumentStorage) maxFileBytes() int64 { return hardMaxDocumentBytes }

func (s *firebaseDocumentStorage) upload(ctx context.Context, contentType string, data []byte) (string, error) {
	key := newDocumentObjectKey()
	query := url.Values{"uploadType": {"media"}, "name": {key}, "ifGenerationMatch": {"0"}}
	endpoint := s.base + "/upload/storage/v1/b/" + url.PathEscape(s.bucket) + "/o?" + query.Encode()
	req, err := http.NewRequestWithContext(ctx, http.MethodPost, endpoint, bytes.NewReader(data))
	if err != nil {
		return "", err
	}
	req.Header.Set("Content-Type", contentType)
	resp, err := s.client.Do(req)
	if err != nil {
		return "", err
	}
	defer resp.Body.Close()
	if resp.StatusCode != http.StatusOK && resp.StatusCode != http.StatusCreated {
		return "", fmt.Errorf("storage upload returned HTTP %d", resp.StatusCode)
	}
	_, _ = io.Copy(io.Discard, io.LimitReader(resp.Body, 16<<10))
	return key, nil
}

func (s *firebaseDocumentStorage) objectRequest(ctx context.Context, method, key string) (*http.Response, error) {
	if !documentObjectKey.MatchString(key) {
		return nil, fmt.Errorf("invalid document object key")
	}
	endpoint := s.base + "/storage/v1/b/" + url.PathEscape(s.bucket) + "/o/" + url.PathEscape(key)
	if method == http.MethodGet {
		endpoint += "?alt=media"
	}
	req, err := http.NewRequestWithContext(ctx, method, endpoint, nil)
	if err != nil {
		return nil, err
	}
	return s.client.Do(req)
}

func (s *firebaseDocumentStorage) read(ctx context.Context, key string) ([]byte, error) {
	resp, err := s.objectRequest(ctx, http.MethodGet, key)
	if err != nil {
		return nil, err
	}
	defer resp.Body.Close()
	if resp.StatusCode != http.StatusOK {
		return nil, fmt.Errorf("storage read returned HTTP %d", resp.StatusCode)
	}
	data, err := io.ReadAll(io.LimitReader(resp.Body, hardMaxDocumentBytes+1))
	if err != nil || len(data) == 0 || int64(len(data)) > hardMaxDocumentBytes {
		return nil, fmt.Errorf("storage document could not be read")
	}
	return data, nil
}

func (s *firebaseDocumentStorage) remove(ctx context.Context, key string) error {
	resp, err := s.objectRequest(ctx, http.MethodDelete, key)
	if err != nil {
		return err
	}
	defer resp.Body.Close()
	if resp.StatusCode != http.StatusNoContent && resp.StatusCode != http.StatusNotFound {
		return fmt.Errorf("storage delete returned HTTP %d", resp.StatusCode)
	}
	return nil
}
