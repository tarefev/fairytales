package game

import (
	"encoding/json"
	"fmt"
	"os"
	"path/filepath"
	"slices"
	"strings"
	"time"
)

// Time rules. The world runs on its own clock in game minutes:
//   - every action takes the minutes the master gives it;
//   - real time adds to it too: slowly while the player is here, fast while he is away or asleep.
const (
	activeGap      = 5 * time.Minute // a pause longer than this means the player stepped away
	activeRate     = 0.5             // game minutes per real minute while the player is active
	awayRate       = 3.0             // game minutes per real minute while he is away: a night of 8 h is a game day
	maxAwayMinutes = 3 * 24 * 60     // one absence moves the world by at most three game days
	tickEvery      = 3 * 60          // the world off-screen moves every three game hours
	startMinute    = 6 * 60          // the game starts at dawn of day one
	keepLog        = 400             // entries kept in the save file
)

// State is one player's game, saved as JSON.
type State struct {
	Minute    int                  `json:"minute"` // game minutes since midnight of day one
	Player    Player               `json:"player"`
	NPCs      map[string]*NPCState `json:"npcs"`
	CanonSong int                  `json:"canon_song"` // how far the book's plot has gone if nobody interferes
	LastSeen  time.Time            `json:"last_seen"`  // real time of the player's last request
	LastTick  int                  `json:"last_tick"`  // game minute of the last off-screen world move
	Rumors    []string             `json:"rumors"`
	World     []string             `json:"world"` // recent off-screen events, newest last
	Rolls     []string             `json:"rolls"` // the dice of the last moves, for looking into later
	Log       []Entry              `json:"log"`
	NextID    int                  `json:"next_id"`
	Save      *Snapshot            `json:"save,omitempty"`
}

type Player struct {
	Location  string   `json:"location"`
	Condition string   `json:"condition"`
	Inventory []string `json:"inventory"`
	Knows     []string `json:"knows"` // what the player has learned, hints about himself included
	// Reputation is what is said about the hero, by group or place: the suitors, Ithaca, the swineherds.
	Reputation []Rumor `json:"reputation"`
}

// Rumor is what one group or place says about the hero.
type Rumor struct {
	Who  string `json:"who"`
	View string `json:"view"`
}

// spread puts new talk about the hero in place of the old talk of the same people.
func (p *Player) spread(news []Rumor) {
	for _, r := range news {
		if strings.TrimSpace(r.Who) == "" || strings.TrimSpace(r.View) == "" {
			continue
		}
		if i := slices.IndexFunc(p.Reputation, func(old Rumor) bool { return strings.EqualFold(old.Who, r.Who) }); i >= 0 {
			p.Reputation[i].View = r.View
		} else {
			p.Reputation = append(p.Reputation, r)
		}
	}
	if len(p.Reputation) > 12 {
		p.Reputation = p.Reputation[len(p.Reputation)-12:]
	}
}

type NPCState struct {
	Location string   `json:"location"`
	Doing    string   `json:"doing"`
	Mood     string   `json:"mood"`
	Attitude int      `json:"attitude"` // to the hero: -5 enemy, 0 stranger, 5 devoted
	Memory   []string `json:"memory"`
	Gone     bool     `json:"gone"` // dead or out of the story
}

// Snapshot is the last safe point; death rolls back to it as if it was a bad dream.
type Snapshot struct {
	Minute    int                  `json:"minute"`
	Player    Player               `json:"player"`
	NPCs      map[string]*NPCState `json:"npcs"`
	CanonSong int                  `json:"canon_song"`
}

// Entry is one line of the story the app shows.
type Entry struct {
	ID    int    `json:"id"`
	Kind  string `json:"kind"` // narration, player, away, dream, rumor
	Text  string `json:"text"`
	Clock string `json:"clock"`
}

// NewState starts a game at the hero's starting place with everyone where the book has them.
func NewState(b *Bible, now time.Time) *State {
	s := &State{
		Minute:    startMinute,
		CanonSong: 1,
		LastSeen:  now,
		LastTick:  startMinute,
		NPCs:      map[string]*NPCState{},
		Player: Player{
			Location:  b.Hero.StartLocation,
			Condition: "цел и невредим, но устал с дороги",
			Inventory: append([]string(nil), b.Hero.Possessions...),
		},
	}
	for _, c := range b.Characters {
		s.NPCs[c.ID] = &NPCState{Location: c.LocationAtStart, Gone: c.StatusAtStart == "dead" && c.Kind != "shade"}
	}
	s.add("narration", b.Hero.Intro)
	s.save()
	return s
}

func (s *State) add(kind, text string) Entry {
	s.NextID++
	e := Entry{ID: s.NextID, Kind: kind, Text: text, Clock: s.Clock()}
	s.Log = append(s.Log, e)
	if len(s.Log) > keepLog {
		s.Log = s.Log[len(s.Log)-keepLog:]
	}
	return e
}

// save remembers the current moment as the place to wake up after a bad dream.
func (s *State) save() {
	npcs := make(map[string]*NPCState, len(s.NPCs))
	for id, n := range s.NPCs {
		copy := *n
		copy.Memory = append([]string(nil), n.Memory...)
		npcs[id] = &copy
	}
	p := s.Player
	p.Inventory = append([]string(nil), s.Player.Inventory...)
	p.Knows = append([]string(nil), s.Player.Knows...)
	s.Save = &Snapshot{Minute: s.Minute, Player: p, NPCs: npcs, CanonSong: s.CanonSong}
}

// restore goes back to the last safe point. The clock does not go back: the night passed.
func (s *State) restore() {
	if s.Save == nil {
		return
	}
	s.Player = s.Save.Player
	s.NPCs = s.Save.NPCs
	s.CanonSong = s.Save.CanonSong
	s.save() // the snapshot must not be shared with the live state
}

// Drift moves the clock by the real time since the player was last seen and says
// whether he was away long enough to be told what happened meanwhile.
func (s *State) Drift(now time.Time) (away bool) {
	gap := now.Sub(s.LastSeen)
	s.LastSeen = now
	if gap <= 0 {
		return false
	}
	active := min(gap, activeGap)
	minutes := active.Minutes() * activeRate
	if gap > activeGap {
		minutes += min((gap-activeGap).Minutes()*awayRate, maxAwayMinutes)
		away = gap > 30*time.Minute
	}
	s.Minute += int(minutes)
	return away
}

// TickDue says whether the world off-screen should move now.
func (s *State) TickDue() bool { return s.Minute-s.LastTick >= tickEvery }

// Clock is the game time as the player reads it.
func (s *State) Clock() string { return ClockAt(s.Minute) }

func ClockAt(minute int) string {
	day := minute/(24*60) + 1
	h := (minute % (24 * 60)) / 60
	part := "глубокая ночь"
	switch {
	case h >= 5 && h < 7:
		part = "рассвет"
	case h >= 7 && h < 11:
		part = "утро"
	case h >= 11 && h < 15:
		part = "полдень"
	case h >= 15 && h < 18:
		part = "день клонится к вечеру"
	case h >= 18 && h < 21:
		part = "вечер"
	case h >= 21:
		part = "ночь"
	}
	return fmt.Sprintf("День %d, %s", day, part)
}

// Store keeps games on disk, one file per player.
type Store struct{ Dir string }

func (st Store) path(player string) string { return filepath.Join(st.Dir, "game-"+player+".json") }

func (st Store) Load(player string) (*State, error) {
	raw, err := os.ReadFile(st.path(player))
	if err != nil {
		return nil, err
	}
	var s State
	if err := json.Unmarshal(raw, &s); err != nil {
		return nil, err
	}
	return &s, nil
}

func (st Store) Save(player string, s *State) error {
	raw, err := json.Marshal(s)
	if err != nil {
		return err
	}
	if err := os.MkdirAll(st.Dir, 0o750); err != nil {
		return err
	}
	tmp := st.path(player) + ".tmp"
	if err := os.WriteFile(tmp, raw, 0o640); err != nil {
		return err
	}
	return os.Rename(tmp, st.path(player))
}
