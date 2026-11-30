package transcribe

import (
	"context"
	"encoding/base64"
	"encoding/json"
	"errors"
	"fmt"
	"net/http"
	"time"

	"github.com/coder/websocket"
)

// LiveRate is the sound the live model takes: 16-bit little-endian mono at 24 kHz.
const LiveRate = 24000

// Heard is what the live model reports: a few new words while the person speaks,
// then once, at the end, the whole text.
type Heard struct {
	Words string
	Final string
	Done  bool
}

// Listener writes speech down while it is being spoken.
type Listener interface {
	// Listen sends the sound from the channel as it comes and reports words as they are
	// heard. When the channel closes, it asks for the final text, reports it and returns.
	Listen(ctx context.Context, sound <-chan []byte, heard func(Heard)) error
	Name() string
}

// LiveOpenAI talks to the realtime transcription endpoint over a WebSocket.
type LiveOpenAI struct {
	Key   string
	Model string
	// URL is the endpoint; empty means OpenAI's own. Tests point it at a local server.
	URL string
}

// Name is the model this listener asks for.
func (l LiveOpenAI) Name() string { return l.Model }

// Listen streams the sound and reports words. The language is left to the model:
// whatever the person speaks, the words come back in it.
func (l LiveOpenAI) Listen(ctx context.Context, sound <-chan []byte, heard func(Heard)) error {
	url := l.URL
	if url == "" {
		url = "wss://api.openai.com/v1/realtime?intent=transcription"
	}
	header := http.Header{}
	header.Set("Authorization", "Bearer "+l.Key)
	conn, _, err := websocket.Dial(ctx, url, &websocket.DialOptions{HTTPHeader: header})
	if err != nil {
		return fmt.Errorf("reach the live model: %w", err)
	}
	conn.SetReadLimit(1 << 20)
	defer conn.CloseNow()

	send := func(event any) error {
		data, err := json.Marshal(event)
		if err != nil {
			return err
		}
		return conn.Write(ctx, websocket.MessageText, data)
	}
	err = send(map[string]any{
		"type": "session.update",
		"session": map[string]any{
			"type": "transcription",
			"audio": map[string]any{
				"input": map[string]any{
					"format": map[string]any{"type": "audio/pcm", "rate": LiveRate},
					"transcription": map[string]any{
						"model":  l.Model,
						"prompt": Hint,
						"delay":  "low",
					},
					// The live model takes no voice detection: we say when the speech is over.
					"turn_detection": nil,
				},
			},
		},
	})
	if err != nil {
		return fmt.Errorf("set up the live model: %w", err)
	}

	// Words come back on their own, while the sound is still going out.
	finished := make(chan error, 1)
	go func() {
		finished <- read(ctx, conn, heard)
	}()

	for chunk := range sound {
		if len(chunk) == 0 {
			continue
		}
		err := send(map[string]any{"type": "input_audio_buffer.append", "audio": base64.StdEncoding.EncodeToString(chunk)})
		if err != nil {
			return fmt.Errorf("send the sound: %w", err)
		}
	}
	// The person stopped: ask for the final text of everything said.
	if err := send(map[string]any{"type": "input_audio_buffer.commit"}); err != nil {
		return fmt.Errorf("finish the sound: %w", err)
	}
	select {
	case err := <-finished:
		return err
	case <-time.After(10 * time.Second):
		return errors.New("the live model gave no final text in 10 seconds")
	case <-ctx.Done():
		return ctx.Err()
	}
}

// read passes the model's words on until the final text, an error, or the end.
func read(ctx context.Context, conn *websocket.Conn, heard func(Heard)) error {
	for {
		_, data, err := conn.Read(ctx)
		if err != nil {
			return fmt.Errorf("read the live model: %w", err)
		}
		var event struct {
			Type       string `json:"type"`
			Delta      string `json:"delta"`
			Transcript string `json:"transcript"`
			Error      struct {
				Message string `json:"message"`
			} `json:"error"`
		}
		if err := json.Unmarshal(data, &event); err != nil {
			continue
		}
		switch event.Type {
		case "conversation.item.input_audio_transcription.delta":
			heard(Heard{Words: event.Delta})
		case "conversation.item.input_audio_transcription.completed":
			heard(Heard{Final: event.Transcript, Done: true})
			return nil
		case "conversation.item.input_audio_transcription.failed":
			return errors.New("the live model could not transcribe the sound")
		case "error":
			return fmt.Errorf("the live model said: %s", event.Error.Message)
		}
	}
}
