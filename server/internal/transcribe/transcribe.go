// Package transcribe turns a short voice recording into text with a speech model.
//
// The phone already writes words down as the player speaks, but in a hurry. When they stop,
// the whole recording comes here once more and the clean text replaces the quick one. The
// sound is only passed on to the model and never kept.
package transcribe

import (
	"bytes"
	"context"
	"encoding/json"
	"fmt"
	"io"
	"mime/multipart"
	"net/http"
	"strings"
	"time"
)

// Hint tells the speech model what it is listening to, so the names of the book come out right.
const Hint = "Игрок говорит ведущему текстовой игры по «Одиссее» Гомера, что делает его герой: " +
	"действия, реплики, обращения. Имена и места из книги: Одиссей, Телемах, Пенелопа, Антиной, " +
	"Евримах, Евмей, Евриклея, Афина, Ментес, Фемий, Итака, Пилос, Спарта, Калипсо, Посейдон."

// Audio is one recording as the phone sent it.
type Audio struct {
	Data []byte
	// FileName carries the format, "voice.m4a": the speech model reads it from the name.
	FileName string
	// Language is the one language to listen for, as an ISO 639-1 code ("en"). It is the
	// language the phone wrote the draft in, so the draft and the clean text never disagree.
	// Empty lets the model work it out.
	Language string
}

// Result is the clean text with what it took.
type Result struct {
	Text  string
	Model string
	Took  time.Duration
}

// Transcriber is one speech provider. The interface lets tests stand in for it.
type Transcriber interface {
	Transcribe(ctx context.Context, audio Audio) (Result, error)
	Name() string
}

// OpenAI talks to the audio transcriptions endpoint.
type OpenAI struct {
	Key    string
	Model  string
	Client *http.Client
	// URL is the endpoint; empty means OpenAI's own. Tests point it at a local server.
	URL string
}

// Name is the model this client asks for.
func (o OpenAI) Name() string { return o.Model }

// Transcribe sends the recording and returns the text the model heard.
func (o OpenAI) Transcribe(ctx context.Context, audio Audio) (Result, error) {
	started := time.Now()
	var body bytes.Buffer
	form := multipart.NewWriter(&body)
	for name, value := range map[string]string{"model": o.Model, "prompt": Hint} {
		if err := form.WriteField(name, value); err != nil {
			return Result{}, fmt.Errorf("build request: %w", err)
		}
	}
	if audio.Language != "" {
		if err := form.WriteField("languages[]", audio.Language); err != nil {
			return Result{}, fmt.Errorf("build request: %w", err)
		}
	}
	file, err := form.CreateFormFile("file", audio.FileName)
	if err != nil {
		return Result{}, fmt.Errorf("build request: %w", err)
	}
	if _, err := file.Write(audio.Data); err != nil {
		return Result{}, fmt.Errorf("build request: %w", err)
	}
	if err := form.Close(); err != nil {
		return Result{}, fmt.Errorf("build request: %w", err)
	}

	url := o.URL
	if url == "" {
		url = "https://api.openai.com/v1/audio/transcriptions"
	}
	request, err := http.NewRequestWithContext(ctx, http.MethodPost, url, &body)
	if err != nil {
		return Result{}, fmt.Errorf("build request: %w", err)
	}
	request.Header.Set("Authorization", "Bearer "+o.Key)
	request.Header.Set("Content-Type", form.FormDataContentType())

	client := o.Client
	if client == nil {
		client = http.DefaultClient
	}
	response, err := client.Do(request)
	if err != nil {
		return Result{}, fmt.Errorf("call the speech model: %w", err)
	}
	defer response.Body.Close()

	payload, err := io.ReadAll(io.LimitReader(response.Body, 1<<20))
	if err != nil {
		return Result{}, fmt.Errorf("read the answer: %w", err)
	}
	if response.StatusCode != http.StatusOK {
		return Result{}, fmt.Errorf("speech model returned %s: %s", response.Status, firstLine(payload))
	}
	var parsed struct {
		Text string `json:"text"`
	}
	if err := json.Unmarshal(payload, &parsed); err != nil {
		return Result{}, fmt.Errorf("read the answer: %w", err)
	}
	return Result{Text: strings.TrimSpace(parsed.Text), Model: o.Model, Took: time.Since(started)}, nil
}

func firstLine(payload []byte) string {
	text := strings.TrimSpace(string(payload))
	if index := strings.IndexByte(text, '\n'); index >= 0 {
		text = text[:index]
	}
	if len(text) > 300 {
		text = text[:300]
	}
	return text
}
