package transcribe

import (
	"context"
	"io"
	"net/http"
	"net/http/httptest"
	"testing"
)

func TestTranscribeSendsTheRecordingAndReadsTheText(t *testing.T) {
	var gotModel, gotPrompt, gotFileName, gotAuth, gotLanguage string
	var gotAudio []byte
	speech := httptest.NewServer(http.HandlerFunc(func(writer http.ResponseWriter, request *http.Request) {
		gotAuth = request.Header.Get("Authorization")
		if err := request.ParseMultipartForm(1 << 20); err != nil {
			t.Errorf("not a form: %v", err)
		}
		gotModel = request.FormValue("model")
		gotPrompt = request.FormValue("prompt")
		gotLanguage = request.FormValue("languages[]")
		file, header, err := request.FormFile("file")
		if err != nil {
			t.Fatalf("no file: %v", err)
		}
		gotFileName = header.Filename
		gotAudio, _ = io.ReadAll(file)
		writer.Header().Set("Content-Type", "application/json")
		_, _ = writer.Write([]byte(`{"text": "  Two eggs and a toast.  "}`))
	}))
	defer speech.Close()

	model := OpenAI{Key: "secret", Model: "gpt-transcribe", URL: speech.URL}
	result, err := model.Transcribe(context.Background(), Audio{Data: []byte("sound"), FileName: "voice.m4a", Language: "en"})
	if err != nil {
		t.Fatalf("transcribe: %v", err)
	}
	if result.Text != "Two eggs and a toast." {
		t.Errorf("text = %q, want it trimmed", result.Text)
	}
	if gotModel != "gpt-transcribe" || gotFileName != "voice.m4a" || string(gotAudio) != "sound" {
		t.Errorf("sent model %q, file %q, audio %q", gotModel, gotFileName, gotAudio)
	}
	if gotPrompt != Hint {
		t.Errorf("prompt = %q, want the food diary hint", gotPrompt)
	}
	if gotLanguage != "en" {
		t.Errorf("language = %q, want the one the draft was written in", gotLanguage)
	}
	if gotAuth != "Bearer secret" {
		t.Errorf("authorization = %q", gotAuth)
	}
}

func TestTranscribeReportsAModelError(t *testing.T) {
	speech := httptest.NewServer(http.HandlerFunc(func(writer http.ResponseWriter, _ *http.Request) {
		http.Error(writer, `{"error": {"message": "bad audio"}}`, http.StatusBadRequest)
	}))
	defer speech.Close()

	model := OpenAI{Key: "secret", Model: "gpt-transcribe", URL: speech.URL}
	if _, err := model.Transcribe(context.Background(), Audio{Data: []byte("x"), FileName: "voice.m4a"}); err == nil {
		t.Fatal("expected an error for a failed call")
	}
}
