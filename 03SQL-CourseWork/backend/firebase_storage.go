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
	"time"

	"golang.org/x/oauth2/google"
)

const storageScope = "https://www.googleapis.com/auth/devstorage.read_write"

var imageObjectKey = regexp.MustCompile(`^images/[0-9a-f]{32}$`)
var storageBucketName = regexp.MustCompile(`^[a-z0-9][a-z0-9._-]{1,220}[a-z0-9]$`)

type firebaseImageStorage struct {
	bucket string
	base   string
	client *http.Client
}

func newFirebaseImageStorage(ctx context.Context, bucket string) (*firebaseImageStorage, error) {
	if !storageBucketName.MatchString(bucket) {
		return nil, fmt.Errorf("invalid Firebase Storage bucket name")
	}
	base := "https://storage.googleapis.com"
	var client *http.Client
	if emulator := os.Getenv("STORAGE_EMULATOR_HOST"); emulator != "" {
		host, _, err := net.SplitHostPort(emulator)
		ip := net.ParseIP(host)
		if err != nil || (host != "localhost" && (ip == nil || !ip.IsLoopback())) {
			return nil, fmt.Errorf("STORAGE_EMULATOR_HOST must be a loopback host and port")
		}
		base = "http://" + emulator
		client = &http.Client{}
	} else {
		var err error
		client, err = google.DefaultClient(ctx, storageScope)
		if err != nil {
			return nil, fmt.Errorf("Firebase Storage application credentials unavailable")
		}
	}
	client.Timeout = 20 * time.Second
	client.CheckRedirect = func(*http.Request, []*http.Request) error { return http.ErrUseLastResponse }
	return &firebaseImageStorage{bucket: bucket, base: base, client: client}, nil
}

func (s *firebaseImageStorage) upload(ctx context.Context, contentType string, data []byte) (string, error) {
	var random [16]byte
	_, _ = rand.Read(random[:])
	key := "images/" + hex.EncodeToString(random[:])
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

func (s *firebaseImageStorage) objectRequest(ctx context.Context, method, key string) (*http.Response, error) {
	if !imageObjectKey.MatchString(key) {
		return nil, fmt.Errorf("invalid image object key")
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

func (s *firebaseImageStorage) read(ctx context.Context, key string) ([]byte, error) {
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
		return nil, fmt.Errorf("storage image could not be read")
	}
	return data, nil
}

func (s *firebaseImageStorage) remove(ctx context.Context, key string) error {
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
