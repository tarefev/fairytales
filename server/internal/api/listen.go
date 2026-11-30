package api

import (
	"context"
	"encoding/json"
	"net/http"
	"sync/atomic"
	"time"

	"github.com/coder/websocket"

	"github.com/tarefev/fairytales/server/internal/transcribe"
)

// A spoken move lasts seconds; past this the session is cut.
const maxListen = 3 * time.Minute

// What the app hears back: a few new words while the person speaks, then the final text.
type listenMessage struct {
	Type    string `json:"type"`
	Text    string `json:"text,omitempty"`
	Message string `json:"message,omitempty"`
}

// listen is a WebSocket. The app sends the sound as binary messages, 16-bit mono at 24 kHz,
// and {"type": "stop"} when the person stops. It hears back {"type": "words", "text": ...}
// as words are heard, then {"type": "done", "text": ...} with the whole text, or
// {"type": "error"} when the live model can't be had. The sound is passed on, not kept.
func (s *Server) listen(writer http.ResponseWriter, request *http.Request) {
	// The server's own deadlines are for ordinary requests; a session runs as long as speech.
	control := http.NewResponseController(writer)
	_ = control.SetReadDeadline(time.Time{})
	_ = control.SetWriteDeadline(time.Time{})

	conn, err := websocket.Accept(writer, request, nil)
	if err != nil {
		s.log.Warn("listen: not a websocket", "error", err)
		return
	}
	conn.SetReadLimit(1 << 20)
	defer conn.CloseNow()

	ctx, cancel := context.WithTimeout(request.Context(), maxListen)
	defer cancel()

	started := time.Now()
	var received, words atomic.Int64
	sound := make(chan []byte, 256)
	go func() {
		defer close(sound)
		for {
			kind, data, err := conn.Read(ctx)
			if err != nil {
				return
			}
			if kind == websocket.MessageBinary {
				received.Add(int64(len(data)))
				select {
				case sound <- data:
				case <-ctx.Done():
					return
				}
				continue
			}
			var message listenMessage
			if json.Unmarshal(data, &message) == nil && message.Type == "stop" {
				return
			}
		}
	}()

	tell := func(message listenMessage) {
		data, _ := json.Marshal(message)
		_ = conn.Write(ctx, websocket.MessageText, data)
	}
	err = s.listener.Listen(ctx, sound, func(heard transcribe.Heard) {
		if heard.Done {
			tell(listenMessage{Type: "done", Text: heard.Final})
			return
		}
		words.Add(1)
		tell(listenMessage{Type: "words", Text: heard.Words})
	})
	if err != nil {
		s.log.Error("listen", "error", err, "model", s.listener.Name())
		tell(listenMessage{Type: "error", Message: "the live model could not be reached"})
		conn.Close(websocket.StatusInternalError, "live model failed")
		return
	}
	s.log.Info("listened", "model", s.listener.Name(), "bytes", received.Load(), "pieces", words.Load(), "ms", time.Since(started).Milliseconds())
	conn.Close(websocket.StatusNormalClosure, "")
}
