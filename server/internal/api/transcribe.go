package api

import (
	"errors"
	"fmt"
	"io"
	"mime"
	"net/http"
	"regexp"
	"strings"

	"github.com/tarefev/fairytales/server/internal/transcribe"
)

// A move spoken into the phone lasts seconds; a few minutes of sound is plenty.
const maxAudioSize = 10 << 20

// languageCode is an ISO 639-1 code, the shape the speech model takes.
var languageCode = regexp.MustCompile(`^[a-z]{2}$`)

type transcribeResponse struct {
	Text string         `json:"text"`
	Meta transcribeMeta `json:"meta"`
}

type transcribeMeta struct {
	Model        string `json:"model"`
	Milliseconds int64  `json:"ms"`
	Bytes        int    `json:"bytes"`
}

// transcribe takes one recording as a form part named "audio", and the language the phone
// wrote its draft in as a part named "language", and answers with the clean text.
// The sound goes on to the speech model and is not kept anywhere.
func (s *Server) transcribe(writer http.ResponseWriter, request *http.Request) {
	audio, err := readAudio(writer, request)
	if err != nil {
		s.log.Warn("bad transcribe request", "error", err, "contentType", request.Header.Get("Content-Type"))
		writeError(writer, http.StatusBadRequest, err.Error())
		return
	}

	context, cancel := contextWithTimeout(request, s.timeout)
	defer cancel()

	result, err := s.transcriber.Transcribe(context, audio)
	if err != nil {
		s.log.Error("transcribe", "error", err, "model", s.transcriber.Name())
		writeError(writer, http.StatusBadGateway, "the speech model could not be reached")
		return
	}
	s.log.Info("transcribed", "model", result.Model, "bytes", len(audio.Data), "ms", result.Took.Milliseconds(), "chars", len(result.Text))
	writeJSON(writer, http.StatusOK, transcribeResponse{
		Text: result.Text,
		Meta: transcribeMeta{Model: result.Model, Milliseconds: result.Took.Milliseconds(), Bytes: len(audio.Data)},
	})
}

func readAudio(writer http.ResponseWriter, request *http.Request) (transcribe.Audio, error) {
	request.Body = http.MaxBytesReader(writer, request.Body, maxAudioSize+64<<10)
	kind, _, err := mime.ParseMediaType(request.Header.Get("Content-Type"))
	if err != nil || !strings.HasPrefix(kind, "multipart/") {
		return transcribe.Audio{}, errors.New("send the recording as a form")
	}
	form, err := request.MultipartReader()
	if err != nil {
		return transcribe.Audio{}, fmt.Errorf("the request is not readable: %w", err)
	}
	audio := transcribe.Audio{}
	for {
		part, err := form.NextPart()
		if errors.Is(err, io.EOF) {
			break
		}
		if err != nil {
			return transcribe.Audio{}, fmt.Errorf("the request is not readable: %w", err)
		}
		switch part.FormName() {
		case "language":
			value, err := io.ReadAll(io.LimitReader(part, 16))
			if err != nil {
				return transcribe.Audio{}, errors.New("the request is not readable")
			}
			language := strings.TrimSpace(string(value))
			if !languageCode.MatchString(language) {
				return transcribe.Audio{}, errors.New("the language should be a two-letter code")
			}
			audio.Language = language
		case "audio":
			data, err := io.ReadAll(io.LimitReader(part, maxAudioSize+1))
			if err != nil {
				return transcribe.Audio{}, errors.New("the recording could not be read")
			}
			if len(data) > maxAudioSize {
				return transcribe.Audio{}, errors.New("that recording is too long")
			}
			audio.Data = data
			audio.FileName = part.FileName()
			if audio.FileName == "" {
				audio.FileName = "voice.m4a"
			}
		}
		_ = part.Close()
	}
	if len(audio.Data) == 0 {
		return transcribe.Audio{}, errors.New("there is no recording")
	}
	return audio, nil
}
