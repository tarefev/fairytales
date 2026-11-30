package transcribe

import (
	"context"
	"encoding/base64"
	"encoding/json"
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"
	"time"

	"github.com/coder/websocket"
)

func TestListenStreamsTheSoundAndPassesTheWordsOn(t *testing.T) {
	var gotModel, gotAuth string
	var gotSound []byte
	model := httptest.NewServer(http.HandlerFunc(func(writer http.ResponseWriter, request *http.Request) {
		gotAuth = request.Header.Get("Authorization")
		conn, err := websocket.Accept(writer, request, nil)
		if err != nil {
			t.Errorf("accept: %v", err)
			return
		}
		defer conn.CloseNow()
		ctx := request.Context()
		for {
			_, data, err := conn.Read(ctx)
			if err != nil {
				return
			}
			var event struct {
				Type    string `json:"type"`
				Audio   string `json:"audio"`
				Session struct {
					Audio struct {
						Input struct {
							Transcription struct {
								Model string `json:"model"`
							} `json:"transcription"`
						} `json:"input"`
					} `json:"audio"`
				} `json:"session"`
			}
			_ = json.Unmarshal(data, &event)
			switch event.Type {
			case "session.update":
				gotModel = event.Session.Audio.Input.Transcription.Model
			case "input_audio_buffer.append":
				chunk, _ := base64.StdEncoding.DecodeString(event.Audio)
				gotSound = append(gotSound, chunk...)
				_ = conn.Write(ctx, websocket.MessageText, []byte(`{"type":"conversation.item.input_audio_transcription.delta","delta":" Two"}`))
			case "input_audio_buffer.commit":
				_ = conn.Write(ctx, websocket.MessageText, []byte(`{"type":"conversation.item.input_audio_transcription.completed","transcript":"Two eggs."}`))
			}
		}
	}))
	defer model.Close()

	sound := make(chan []byte, 2)
	sound <- []byte("ab")
	sound <- []byte("cd")
	close(sound)

	var words []string
	var final string
	listener := LiveOpenAI{Key: "secret", Model: "gpt-live-transcribe", URL: "ws" + strings.TrimPrefix(model.URL, "http")}
	ctx, cancel := context.WithTimeout(context.Background(), 5*time.Second)
	defer cancel()
	err := listener.Listen(ctx, sound, func(heard Heard) {
		if heard.Done {
			final = heard.Final
			return
		}
		words = append(words, heard.Words)
	})
	if err != nil {
		t.Fatalf("listen: %v", err)
	}
	if final != "Two eggs." {
		t.Errorf("final = %q", final)
	}
	if len(words) == 0 {
		t.Error("no words passed on while the sound was going out")
	}
	if string(gotSound) != "abcd" || gotModel != "gpt-live-transcribe" || gotAuth != "Bearer secret" {
		t.Errorf("model got sound %q, model %q, auth %q", gotSound, gotModel, gotAuth)
	}
}
