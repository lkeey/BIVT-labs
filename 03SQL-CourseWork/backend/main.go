package main

import (
	"context"
	"database/sql"
	"errors"
	"log/slog"
	"net/http"
	"net/url"
	"os"
	"os/signal"
	"strconv"
	"strings"
	"syscall"
	"time"

	_ "github.com/jackc/pgx/v5/stdlib"
	_ "github.com/microsoft/go-mssqldb"
)

type server struct {
	db               *appDB
	auth             *firebaseTokenVerifier
	logger           *slog.Logger
	origin           string
	maxDocumentBytes int64
	documentStorage  documentFileStorage
}

func main() {
	logger := slog.New(slog.NewJSONHandler(os.Stdout, nil))
	sqlServerDSN := os.Getenv("SQLSERVER_DSN")
	postgresDSN := os.Getenv("POSTGRES_DSN")
	if postgresDSN == "" {
		postgresDSN = os.Getenv("DATABASE_URL")
	}
	projectID := os.Getenv("FIREBASE_PROJECT_ID")
	firebaseAPIKey := os.Getenv("FIREBASE_WEB_API_KEY")
	origin := os.Getenv("CORS_ORIGIN")
	maxDocumentBytes := int64(hardMaxDocumentBytes)
	if raw := os.Getenv("MAX_DOCUMENT_BYTES"); raw != "" {
		parsed, err := strconv.ParseInt(raw, 10, 64)
		if err != nil || parsed < 1 || parsed > hardMaxDocumentBytes {
			logger.Error("MAX_DOCUMENT_BYTES must be an integer from 1 to 10485760")
			os.Exit(1)
		}
		maxDocumentBytes = parsed
	}
	if (sqlServerDSN == "") == (postgresDSN == "") || projectID == "" || firebaseAPIKey == "" || origin == "" {
		logger.Error("set exactly one of SQLSERVER_DSN or POSTGRES_DSN/DATABASE_URL, plus FIREBASE_PROJECT_ID, FIREBASE_WEB_API_KEY and CORS_ORIGIN")
		os.Exit(1)
	}
	parsedOrigin, err := url.Parse(origin)
	if err != nil || parsedOrigin.Host == "" || parsedOrigin.User != nil ||
		parsedOrigin.Path != "" || parsedOrigin.RawQuery != "" || parsedOrigin.Fragment != "" ||
		(parsedOrigin.Scheme != "https" && !(parsedOrigin.Scheme == "http" &&
			strings.HasPrefix(parsedOrigin.Host, "localhost:"))) {
		logger.Error("CORS_ORIGIN must be an exact HTTPS origin or local development origin")
		os.Exit(1)
	}

	authClient := newFirebaseTokenVerifier(projectID, firebaseAPIKey)
	var documentStorage documentFileStorage
	bucket := os.Getenv("FIREBASE_STORAGE_BUCKET")
	firestoreProject := os.Getenv("FIRESTORE_DOCUMENT_PROJECT")
	switch {
	case bucket != "" && firestoreProject != "":
		logger.Error("set only one of FIREBASE_STORAGE_BUCKET or FIRESTORE_DOCUMENT_PROJECT")
		os.Exit(1)
	case bucket != "":
		documentStorage, err = newFirebaseDocumentStorage(context.Background(), bucket)
		if err != nil {
			logger.Error("Firebase Storage initialization failed", "error", err)
			os.Exit(1)
		}
	case firestoreProject != "":
		documentStorage, err = newFirestoreDocumentStorage(context.Background(), firestoreProject)
		if err != nil {
			logger.Error("Firestore document storage initialization failed", "error", err)
			os.Exit(1)
		}
	}
	driver, dsn := "sqlserver", sqlServerDSN
	if postgresDSN != "" {
		driver, dsn = "pgx", postgresDSN
	}
	rawDB, err := sql.Open(driver, dsn)
	if err != nil {
		logger.Error("SQL driver initialization failed", "error", err)
		os.Exit(1)
	}
	db := &appDB{DB: rawDB, postgres: driver == "pgx"}
	defer db.Close()
	db.SetMaxOpenConns(12)
	if db.isPostgres() {
		// Serverless PostgreSQL can suspend when requests stop using connections.
		db.SetMaxIdleConns(0)
	} else {
		db.SetMaxIdleConns(6)
	}
	db.SetConnMaxLifetime(30 * time.Minute)
	s := &server{db: db, auth: authClient, logger: logger, origin: origin,
		maxDocumentBytes: maxDocumentBytes, documentStorage: documentStorage}
	addr := os.Getenv("ADDR")
	if addr == "" {
		port := os.Getenv("PORT")
		if port == "" {
			port = "8080"
		}
		addr = ":" + port
	}
	httpServer := &http.Server{
		Addr:              addr,
		Handler:           s.routes(),
		ReadHeaderTimeout: 5 * time.Second,
		ReadTimeout:       20 * time.Second,
		WriteTimeout:      100 * time.Second,
		IdleTimeout:       90 * time.Second,
		MaxHeaderBytes:    16 << 10,
	}
	stopCtx, stop := signal.NotifyContext(context.Background(), os.Interrupt, syscall.SIGTERM)
	defer stop()
	go func() {
		<-stopCtx.Done()
		shutdownCtx, done := context.WithTimeout(context.Background(), 10*time.Second)
		defer done()
		if err := httpServer.Shutdown(shutdownCtx); err != nil && !errors.Is(err, http.ErrServerClosed) {
			logger.Error("HTTP shutdown failed", "error", err)
		}
	}()
	logger.Info("coursework API listening", "addr", addr)
	if err := httpServer.ListenAndServe(); err != nil && !errors.Is(err, http.ErrServerClosed) {
		logger.Error("HTTP server failed", "error", err)
		os.Exit(1)
	}
}

func (s *server) routes() http.Handler {
	mux := http.NewServeMux()
	mux.HandleFunc("GET /healthz", func(w http.ResponseWriter, _ *http.Request) {
		writeJSON(w, http.StatusOK, map[string]string{"status": "ok"})
	})
	mux.HandleFunc("GET /readyz", func(w http.ResponseWriter, r *http.Request) {
		ctx, cancel := context.WithTimeout(r.Context(), 2*time.Second)
		defer cancel()
		if err := s.db.PingContext(ctx); err != nil {
			problem(w, http.StatusServiceUnavailable, "DATABASE_UNAVAILABLE", "База данных недоступна")
			return
		}
		writeJSON(w, http.StatusOK, map[string]string{"status": "ready"})
	})
	mux.HandleFunc("GET /api/v1/auth/sessions/current", s.withUser(s.currentSession))
	mux.HandleFunc("GET /api/v1/users/{userId}", s.withUser(s.getProfile))
	mux.HandleFunc("GET /api/v1/communities", s.withUser(s.listCommunities))
	mux.HandleFunc("POST /api/v1/communities", s.withUser(s.createCommunity))
	mux.HandleFunc("GET /api/v1/communities/{communityId}", s.withUser(s.getCommunity))
	mux.HandleFunc("POST /api/v1/communities/{communityId}/memberships", s.withUser(s.requestMembership))
	mux.HandleFunc("GET /api/v1/communities/{communityId}/memberships", s.withUser(s.listPendingMemberships))
	mux.HandleFunc("PATCH /api/v1/communities/{communityId}/memberships/{userId}", s.withUser(s.setMembership))
	mux.HandleFunc("DELETE /api/v1/communities/{communityId}/memberships/current", s.withUser(s.leaveCommunity))
	mux.HandleFunc("PUT /api/v1/users/{userId}/follow", s.withUser(s.followUser))
	mux.HandleFunc("DELETE /api/v1/users/{userId}/follow", s.withUser(s.unfollowUser))
	mux.HandleFunc("GET /api/v1/communities/{communityId}/posts", s.withUser(s.listPosts))
	mux.HandleFunc("POST /api/v1/communities/{communityId}/posts", s.withUser(s.createPost))
	mux.HandleFunc("GET /api/v1/posts/{postId}", s.withUser(s.getPost))
	mux.HandleFunc("PATCH /api/v1/posts/{postId}", s.withUser(s.editPost))
	mux.HandleFunc("DELETE /api/v1/posts/{postId}", s.withUser(s.deletePost))
	mux.HandleFunc("GET /api/v1/posts/{postId}/comments", s.withUser(s.listComments))
	mux.HandleFunc("POST /api/v1/posts/{postId}/comments", s.withUser(s.createComment))
	mux.HandleFunc("GET /api/v1/comments/{commentId}", s.withUser(s.getComment))
	mux.HandleFunc("PATCH /api/v1/comments/{commentId}", s.withUser(s.editComment))
	mux.HandleFunc("DELETE /api/v1/comments/{commentId}", s.withUser(s.deleteComment))
	mux.HandleFunc("PUT /api/v1/content/{contentId}/reaction", s.withUser(s.setReaction))
	mux.HandleFunc("DELETE /api/v1/content/{contentId}/reaction", s.withUser(s.removeReaction))
	mux.HandleFunc("PUT /api/v1/content/{contentId}/moderation/hide", s.withUser(s.moderateContent))
	mux.HandleFunc("GET /api/v1/communities/{communityId}/documents", s.withUser(s.listDocuments))
	mux.HandleFunc("POST /api/v1/communities/{communityId}/documents", s.withUser(s.createDocument))
	mux.HandleFunc("GET /api/v1/documents/{documentId}", s.withUser(s.getDocument))
	mux.HandleFunc("POST /api/v1/documents/{documentId}/versions", s.withUser(s.createDocumentVersion))
	mux.HandleFunc("GET /api/v1/documents/{documentId}/file", s.withUser(s.getDocumentFile))
	mux.HandleFunc("GET /api/v1/feed", s.withUser(s.getFeed))
	return s.withCORS(mux)
}
