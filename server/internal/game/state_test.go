package game

import (
	"errors"
	"io/fs"
	"testing"
	"time"
)

func TestClock(t *testing.T) {
	for minute, want := range map[int]string{
		6 * 60:            "День 1, рассвет",
		9 * 60:            "День 1, утро",
		24*60 + 12*60:     "День 2, полдень",
		2*24*60 + 22*60:   "День 3, ночь",
		2*24*60 + 2*60:    "День 3, глубокая ночь",
		24*60 + 16*60 + 1: "День 2, день клонится к вечеру",
	} {
		if got := ClockAt(minute); got != want {
			t.Errorf("ClockAt(%d) = %q, want %q", minute, got, want)
		}
	}
}

func TestDriftSlowWhileHereFastWhileAway(t *testing.T) {
	t0 := time.Date(2026, 11, 30, 12, 0, 0, 0, time.UTC)
	s := &State{Minute: 600, LastSeen: t0}

	if away := s.Drift(t0.Add(2 * time.Minute)); away || s.Minute != 601 {
		t.Fatalf("two real minutes at the screen: minute %d away %v, want 601 false", s.Minute, away)
	}
	before := s.Minute
	if away := s.Drift(t0.Add(2*time.Minute + 8*time.Hour)); !away {
		t.Fatal("a night away must count as away")
	}
	if got := s.Minute - before; got < 22*60 || got > 26*60 {
		t.Fatalf("a night away moved the world by %d game minutes, want about a day", got)
	}
	before = s.Minute
	s.Drift(s.LastSeen.Add(30 * 24 * time.Hour))
	if got := s.Minute - before; got > maxAwayMinutes+60 {
		t.Fatalf("a month away moved the world by %d minutes, want at most %d", got, maxAwayMinutes)
	}
}

func TestBadDreamRollsBackButTimeGoesOn(t *testing.T) {
	s := &State{Minute: 500, NPCs: map[string]*NPCState{"eumaeus": {Location: "hut"}}, Player: Player{Location: "hut", Inventory: []string{"посох"}}}
	s.save()
	s.Minute = 700
	s.Player.Location = "palace"
	s.Player.Inventory = append(s.Player.Inventory, "меч")
	s.NPCs["eumaeus"].Location = "palace"
	s.restore()
	if s.Player.Location != "hut" || len(s.Player.Inventory) != 1 || s.NPCs["eumaeus"].Location != "hut" {
		t.Fatalf("after the dream: %+v, eumaeus at %s", s.Player, s.NPCs["eumaeus"].Location)
	}
	if s.Minute != 700 {
		t.Fatalf("the clock went back to %d; the night of the dream has passed", s.Minute)
	}
	s.NPCs["eumaeus"].Location = "field"
	if s.Save.NPCs["eumaeus"].Location != "hut" {
		t.Fatal("the save point must not share state with the live game")
	}
}

func TestOdysseyLoads(t *testing.T) {
	b, err := Load("odyssey")
	if errors.Is(err, fs.ErrNotExist) {
		t.Skip("the odyssey world is not prepared yet")
	}
	if err != nil {
		t.Fatal(err)
	}
	if b.Hero.Name == "" || b.Hero.Intro == "" || b.Place(b.Hero.StartLocation) == nil {
		t.Fatalf("hero is incomplete or starts nowhere: %q at %q", b.Hero.Name, b.Hero.StartLocation)
	}
	if len(b.Characters) < 60 {
		t.Fatalf("only %d characters", len(b.Characters))
	}
	if b.World.Style.Summary == "" || len(b.World.Songs) != 24 {
		t.Fatalf("style %q, %d songs", b.World.Style.Summary, len(b.World.Songs))
	}
	s := NewState(b, time.Now())
	if len(s.Log) != 1 || s.Save == nil {
		t.Fatal("a new game starts with the intro and a save point")
	}
	if len(b.staticPrompt()) < 10000 {
		t.Fatal("the cached world prompt looks too short")
	}
}
