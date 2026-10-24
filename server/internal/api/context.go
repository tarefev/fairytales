package api

import (
	"context"
	"net/http"
	"time"
)

// contextWithTimeout keeps the request's own cancellation and adds our limit on top.
func contextWithTimeout(request *http.Request, timeout time.Duration) (context.Context, context.CancelFunc) {
	return context.WithTimeout(request.Context(), timeout)
}
