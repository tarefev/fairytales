package game

import (
	"testing"
)

func TestDiceFollowWeights(t *testing.T) {
	options := []option{{What: "насмехается", Weight: 7}, {What: "молчит", Weight: 2}, {What: "бьёт", Weight: 1}}
	e := &Engine{}
	// A roll from 1 to 7 falls on the first, 8–9 on the second, 10 on the third.
	for roll, want := range map[int]string{1: "насмехается", 7: "насмехается", 8: "молчит", 9: "молчит", 10: "бьёт"} {
		e.dice = func(n int) int {
			if n != 10 {
				t.Fatalf("total weight %d, want 10", n)
			}
			return roll - 1
		}
		p := e.rollOne("antinous", "Антиной", options)
		if p.What != want || p.Roll != roll || p.Of != 10 || len(p.Passed) != 2 {
			t.Errorf("roll %d: got %+v, want %q", roll, p, want)
		}
	}
}

func TestDiceSurviveZeroWeights(t *testing.T) {
	e := &Engine{dice: func(n int) int { return n - 1 }}
	p := e.rollOne("x", "X", []option{{What: "а", Weight: 0}, {What: "б", Weight: 0}})
	if p.What != "б" || p.Of != 2 {
		t.Fatalf("got %+v", p)
	}
}

func TestReputationReplacesTheSamePeople(t *testing.T) {
	var p Player
	p.spread([]Rumor{{Who: "Женихи", View: "приблуда в лисьей шапке"}, {Who: "Итака", View: "чужак с фракийским луком"}})
	p.spread([]Rumor{{Who: "женихи", View: "наглец, что посмел перечить Антиною"}, {Who: "", View: "пусто"}})
	if len(p.Reputation) != 2 || p.Reputation[0].View != "наглец, что посмел перечить Антиною" {
		t.Fatalf("reputation: %+v", p.Reputation)
	}
}

func TestAttitudeStaysOnTheScale(t *testing.T) {
	b := &Bible{byID: map[string]*Character{"antinous": {ID: "antinous"}}, places: map[string]*Location{}}
	e := &Engine{bible: b}
	s := &State{NPCs: map[string]*NPCState{"antinous": {}}}
	e.applyNPCs(s, []npcUpdate{{ID: "antinous", Attitude: -9}})
	if s.NPCs["antinous"].Attitude != -5 {
		t.Fatalf("attitude %d, want -5", s.NPCs["antinous"].Attitude)
	}
}
