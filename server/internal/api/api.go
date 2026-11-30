// Package api serves the app: a couple of endpoints, a shared token and a rate limit.
package api

import (
	"crypto/subtle"
	"encoding/json"
	"log/slog"
	"net"
	"net/http"
	"sync"
	"time"

	"github.com/tarefev/fairytales/server/internal/game"
	"github.com/tarefev/fairytales/server/internal/recognize"
	"github.com/tarefev/fairytales/server/internal/speak"
	"github.com/tarefev/fairytales/server/internal/transcribe"
)

// Requests one address may make per minute. The endpoint costs money on every call.
const requestsPerMinute = 30

// Server holds what the handlers need.
type Server struct {
	model   recognize.Model
	token   string
	timeout time.Duration
	limiter *limiter
	log     *slog.Logger
	game    *game.Engine
	// voice: off until WithVoice
	transcriber transcribe.Transcriber
	listener    transcribe.Listener
	speaker     speak.Speaker
}

// New builds the server. An empty token turns the check off, which is only for local work.
func New(model recognize.Model, token string, timeout time.Duration, log *slog.Logger) *Server {
	return &Server{
		model:   model,
		token:   token,
		timeout: timeout,
		limiter: newLimiter(requestsPerMinute, time.Minute),
		log:     log,
	}
}

// Handler is the whole HTTP surface.
func (s *Server) Handler() http.Handler {
	mux := http.NewServeMux()
	mux.HandleFunc("GET /health", func(writer http.ResponseWriter, _ *http.Request) {
		writeJSON(writer, http.StatusOK, map[string]string{"status": "ok"})
	})
	mux.Handle("POST /v1/recognize", s.authorized(http.HandlerFunc(s.recognize)))
	mux.Handle("GET /v1/game", s.authorized(http.HandlerFunc(s.gameOpen)))
	mux.Handle("POST /v1/game/act", s.authorized(http.HandlerFunc(s.gameAct)))
	if s.transcriber != nil {
		mux.Handle("POST /v1/transcribe", s.authorized(http.HandlerFunc(s.transcribe)))
		mux.Handle("GET /v1/listen", s.authorized(http.HandlerFunc(s.listen)))
		mux.Handle("POST /v1/speak", s.authorized(http.HandlerFunc(s.speak)))
	}
	return s.logged(s.limited(mux))
}

func (s *Server) authorized(next http.Handler) http.Handler {
	return http.HandlerFunc(func(writer http.ResponseWriter, request *http.Request) {
		if s.token != "" {
			given := request.Header.Get("Authorization")
			want := "Bearer " + s.token
			if subtle.ConstantTimeCompare([]byte(given), []byte(want)) != 1 {
				writeError(writer, http.StatusUnauthorized, "not allowed")
				return
			}
		}
		next.ServeHTTP(writer, request)
	})
}

func (s *Server) limited(next http.Handler) http.Handler {
	return http.HandlerFunc(func(writer http.ResponseWriter, request *http.Request) {
		if request.URL.Path != "/health" && !s.limiter.allow(address(request)) {
			writeError(writer, http.StatusTooManyRequests, "too many requests")
			return
		}
		next.ServeHTTP(writer, request)
	})
}

func (s *Server) logged(next http.Handler) http.Handler {
	return http.HandlerFunc(func(writer http.ResponseWriter, request *http.Request) {
		started := time.Now()
		recorder := &statusWriter{ResponseWriter: writer, status: http.StatusOK}
		next.ServeHTTP(recorder, request)
		s.log.Info("request",
			"method", request.Method,
			"path", request.URL.Path,
			"status", recorder.status,
			"ms", time.Since(started).Milliseconds(),
		)
	})
}

type statusWriter struct {
	http.ResponseWriter
	status int
}

func (w *statusWriter) WriteHeader(status int) {
	w.status = status
	w.ResponseWriter.WriteHeader(status)
}

// Unwrap lets the WebSocket take the connection over, and lets a handler set its deadlines.
func (w *statusWriter) Unwrap() http.ResponseWriter { return w.ResponseWriter }

func address(request *http.Request) string {
	// Caddy runs in front, so the real address arrives in a header.
	if forwarded := request.Header.Get("X-Forwarded-For"); forwarded != "" {
		return forwarded
	}
	host, _, err := net.SplitHostPort(request.RemoteAddr)
	if err != nil {
		return request.RemoteAddr
	}
	return host
}

// limiter allows a number of requests per address in a window.
type limiter struct {
	mutex  sync.Mutex
	seen   map[string][]time.Time
	limit  int
	window time.Duration
}

func newLimiter(limit int, window time.Duration) *limiter {
	return &limiter{seen: map[string][]time.Time{}, limit: limit, window: window}
}

func (l *limiter) allow(address string) bool {
	now := time.Now()
	l.mutex.Lock()
	defer l.mutex.Unlock()

	fresh := l.seen[address][:0]
	for _, at := range l.seen[address] {
		if now.Sub(at) < l.window {
			fresh = append(fresh, at)
		}
	}
	if len(fresh) >= l.limit {
		l.seen[address] = fresh
		return false
	}
	l.seen[address] = append(fresh, now)
	return true
}

func writeJSON(writer http.ResponseWriter, status int, body any) {
	writer.Header().Set("Content-Type", "application/json; charset=utf-8")
	writer.WriteHeader(status)
	_ = json.NewEncoder(writer).Encode(body)
}

func writeError(writer http.ResponseWriter, status int, message string) {
	writeJSON(writer, status, map[string]string{"error": message})
}
