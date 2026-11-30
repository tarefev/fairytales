package api

import (
	"encoding/json"
	"net/http"
	"strings"
	"unicode/utf8"

	"github.com/tarefev/fairytales/server/internal/speak"
	"github.com/tarefev/fairytales/server/internal/transcribe"
)

// The longest piece of the story the narrator reads in one request.
const maxSpeakRunes = 12000

// WithVoice turns on the microphone (clean and live transcription) and the narrator.
func (s *Server) WithVoice(transcriber transcribe.Transcriber, listener transcribe.Listener, speaker speak.Speaker) *Server {
	s.transcriber, s.listener, s.speaker = transcriber, listener, speaker
	return s
}

// speak reads a piece of the story aloud and answers with MP3.
func (s *Server) speak(writer http.ResponseWriter, request *http.Request) {
	var body struct {
		Text string `json:"text"`
	}
	if err := json.NewDecoder(http.MaxBytesReader(writer, request.Body, 64<<10)).Decode(&body); err != nil {
		writeError(writer, http.StatusBadRequest, "send the text to read")
		return
	}
	text := strings.TrimSpace(body.Text)
	if text == "" || utf8.RuneCountInString(text) > maxSpeakRunes {
		writeError(writer, http.StatusBadRequest, "nothing to read, or too much at once")
		return
	}
	ctx, cancel := contextWithTimeout(request, gameTimeout)
	defer cancel()
	audio, err := s.speaker.Speak(ctx, text)
	if err != nil {
		s.log.Error("speak", "error", err)
		writeError(writer, http.StatusBadGateway, "the narrator is silent")
		return
	}
	s.log.Info("spoke", "chars", utf8.RuneCountInString(text), "bytes", len(audio))
	writer.Header().Set("Content-Type", "audio/mpeg")
	writer.Header().Set("Cache-Control", "private, max-age=604800")
	_, _ = writer.Write(audio)
}
