package speak

import (
	"context"
	"strings"
	"testing"
	"unicode/utf8"
)

func TestPiecesKeepEverythingAndStayShort(t *testing.T) {
	paragraph := strings.Repeat("Встала из мрака младая с перстами пурпурными Эос. ", 40)
	text := paragraph + "\n" + paragraph + "\nКонец!"
	parts := pieces(text, 500)
	if len(parts) < 4 {
		t.Fatalf("expected several pieces, got %d", len(parts))
	}
	joined := strings.Join(strings.Fields(strings.Join(parts, " ")), " ")
	if joined != strings.Join(strings.Fields(text), " ") {
		t.Fatal("pieces lost or changed words")
	}
	for _, p := range parts {
		if utf8.RuneCountInString(p) > 500 {
			t.Fatalf("piece of %d runes", utf8.RuneCountInString(p))
		}
	}
}

type counting struct{ calls int }

func (c *counting) Speak(_ context.Context, text string) ([]byte, error) {
	c.calls++
	return []byte("mp3:" + text), nil
}

func TestCachedPaysOnce(t *testing.T) {
	inner := &counting{}
	c := Cached{Speaker: inner, Dir: t.TempDir()}
	for range 3 {
		audio, err := c.Speak(context.Background(), "Муза, скажи мне о том многоопытном муже")
		if err != nil || !strings.HasPrefix(string(audio), "mp3:") {
			t.Fatalf("audio %q err %v", audio, err)
		}
	}
	if inner.calls != 1 {
		t.Fatalf("the voice model was asked %d times, want once", inner.calls)
	}
}
