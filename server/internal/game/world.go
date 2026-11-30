// Package game is the text MUD: a world bible read once from a book, a hero, and a world
// that moves on its own clock. Claude is the game master.
package game

import (
	"embed"
	"encoding/json"
	"fmt"
	"io/fs"
	"path"
	"strings"
)

//go:embed world
var worlds embed.FS

// Bible is everything prepared from the book before play: see cmd/bible.
type Bible struct {
	World      World
	Characters []Character
	Hero       Hero
	byID       map[string]*Character
	places     map[string]*Location
}

type World struct {
	Style     Style      `json:"style"`
	Locations []Location `json:"locations"`
	Songs     []Song     `json:"songs"`
	Rules     []string   `json:"world_rules"`
	StartOpts []Start    `json:"start_options"`
}

type Style struct {
	Summary        string   `json:"summary"`
	NarrationRules []string `json:"narration_rules"`
	DialogueRules  []string `json:"dialogue_rules"`
	Address        []string `json:"forms_of_address"`
	Epithets       []string `json:"epithets"`
	Vocabulary     []string `json:"vocabulary"`
	Avoid          []string `json:"avoid"`
	Samples        []string `json:"sample_passages"`
}

type Location struct {
	ID          string `json:"id"`
	Name        string `json:"name"`
	Kind        string `json:"kind"`
	Region      string `json:"region"`
	Description string `json:"description"`
	Senses      string `json:"senses"`
	Connections []struct {
		To  string `json:"to"`
		How string `json:"how"`
	} `json:"connections"`
	WhoLives string `json:"who_lives"`
}

type Song struct {
	Number     int      `json:"number"`
	Title      string   `json:"title"`
	Summary    string   `json:"summary"`
	Locations  []string `json:"locations"`
	Characters []string `json:"characters"`
}

type Start struct {
	ID         string `json:"id"`
	Title      string `json:"title"`
	Song       int    `json:"song"`
	Situation  string `json:"situation"`
	PlayerHook string `json:"player_hook"`
}

type Relationship struct {
	With     string `json:"with"`
	Attitude string `json:"attitude"`
}

// Character is a person of the book or a background extra; extras have Kind "extra".
type Character struct {
	ID              string         `json:"id"`
	Name            string         `json:"name"`
	Aliases         []string       `json:"aliases"`
	Kind            string         `json:"kind"`
	Importance      string         `json:"importance"`
	StatusAtStart   string         `json:"status_at_start"`
	Role            string         `json:"role"`
	Appearance      string         `json:"appearance"`
	Personality     string         `json:"personality"`
	Speech          string         `json:"speech_style"`
	Motivation      string         `json:"motivation"`
	Fears           string         `json:"fears"`
	Secret          string         `json:"secret"`
	Agenda          []string       `json:"agenda"`
	Relationships   []Relationship `json:"relationships"`
	LocationAtStart string         `json:"location_at_start"`
	Arc             string         `json:"arc"`
	Songs           []int          `json:"songs"`
	// extras only
	Occupation string `json:"occupation"`
	Home       string `json:"home"`
	Hook       string `json:"hook"`
}

// Hero is the player's character, invented once before play. Only the master sees all of it.
type Hero struct {
	Name          string   `json:"name"`
	Epithet       string   `json:"epithet"`
	Look          string   `json:"look"`
	TrueIdentity  string   `json:"true_identity"`
	Origin        string   `json:"origin"`
	WhyHere       string   `json:"why_here"`
	Secret        string   `json:"secret"`
	Skills        []string `json:"skills"`
	Possessions   []string `json:"possessions"`
	StartLocation string   `json:"start_location"`
	KnowsHim      []struct {
		ID  string `json:"id"`
		How string `json:"how"`
	} `json:"knows_him"`
	HintSeeds []string `json:"hint_seeds"`
	Intro     string   `json:"intro"`
}

// Load reads one prepared world, e.g. "odyssey".
func Load(name string) (*Bible, error) {
	dir := path.Join("world", name)
	read := func(file string, into any) error {
		raw, err := fs.ReadFile(worlds, path.Join(dir, file))
		if err != nil {
			return err
		}
		if err := json.Unmarshal(raw, into); err != nil {
			return fmt.Errorf("%s: %w", file, err)
		}
		return nil
	}
	b := &Bible{}
	var chars struct {
		Characters []Character `json:"characters"`
	}
	var extras struct {
		Extras []Character `json:"extras"`
	}
	for file, into := range map[string]any{"world.json": &b.World, "characters.json": &chars, "extras.json": &extras, "hero.json": &b.Hero} {
		if err := read(file, into); err != nil {
			return nil, err
		}
	}
	for i := range extras.Extras {
		e := &extras.Extras[i]
		e.Kind, e.Importance, e.StatusAtStart, e.LocationAtStart = "extra", "extra", "alive", e.Home
		if e.Role == "" {
			e.Role = e.Occupation
		}
	}
	b.Characters = append(chars.Characters, extras.Extras...)
	b.byID = map[string]*Character{}
	for i := range b.Characters {
		b.byID[b.Characters[i].ID] = &b.Characters[i]
	}
	b.places = map[string]*Location{}
	for i := range b.World.Locations {
		b.places[b.World.Locations[i].ID] = &b.World.Locations[i]
	}
	return b, nil
}

func (b *Bible) Character(id string) *Character { return b.byID[id] }
func (b *Bible) Place(id string) *Location      { return b.places[id] }

func (b *Bible) PlaceName(id string) string {
	if p := b.places[id]; p != nil {
		return p.Name
	}
	return id
}

// staticPrompt is the part of every request that never changes during play: it goes into
// the prompt cache once and is read from there on every turn.
func (b *Bible) staticPrompt() string {
	var s strings.Builder
	w := func(format string, args ...any) { fmt.Fprintf(&s, format, args...) }
	w("# Мир игры: «Одиссея» Гомера в переводе Жуковского\n\n## Стиль\n%s\n", b.World.Style.Summary)
	list := func(title string, items []string) {
		if len(items) == 0 {
			return
		}
		w("\n%s:\n", title)
		for _, it := range items {
			w("- %s\n", it)
		}
	}
	list("Повествование", b.World.Style.NarrationRules)
	list("Речь персонажей", b.World.Style.DialogueRules)
	list("Обращения", b.World.Style.Address)
	list("Эпитеты", b.World.Style.Epithets)
	list("Лексика", b.World.Style.Vocabulary)
	list("Избегать", b.World.Style.Avoid)
	w("\nОбразцы слога из книги:\n")
	for _, p := range b.World.Style.Samples {
		w("«%s»\n\n", p)
	}
	list("\n## Законы мира", b.World.Rules)
	w("\n## Места (id — название — описание — пути)\n")
	for _, l := range b.World.Locations {
		var ways []string
		for _, c := range l.Connections {
			ways = append(ways, c.To+": "+c.How)
		}
		w("- %s — %s (%s, %s). %s Пути: %s\n", l.ID, l.Name, l.Kind, l.Region, l.Description, strings.Join(ways, "; "))
	}
	w("\n## Ход сюжета книги по песням (канон)\n")
	for _, song := range b.World.Songs {
		w("%d. %s — %s\n", song.Number, song.Title, song.Summary)
	}
	w("\n## Все персонажи (id — имя — кто — мотивация)\n")
	for _, c := range b.Characters {
		w("- %s — %s — %s — %s\n", c.ID, c.Name, c.Role, c.Motivation)
	}
	h := b.Hero
	w("\n## Герой игрока (знает только ведущий; игроку открывать лишь намёками)\n")
	w("Имя: %s, %s. Внешность: %s\nКто он на самом деле: %s\nОткуда: %s\nЗачем здесь: %s\nТайна: %s\nУмения: %s\nКто может его узнать: ",
		h.Name, h.Epithet, h.Look, h.TrueIdentity, h.Origin, h.WhyHere, h.Secret, strings.Join(h.Skills, "; "))
	for _, k := range h.KnowsHim {
		w("%s (%s); ", k.ID, k.How)
	}
	w("\nНамёки, которые можно раскрывать постепенно, по одному, через взаимодействие:\n")
	for _, hint := range h.HintSeeds {
		w("- %s\n", hint)
	}
	return s.String()
}

// profile is the full card of a character for the scene where they are.
func (c *Character) profile() string {
	var rel []string
	for _, r := range c.Relationships {
		rel = append(rel, r.With+": "+r.Attitude)
	}
	return fmt.Sprintf("%s (%s, %s). %s Внешность: %s Характер: %s Речь: %s Хочет: %s Боится: %s Тайна: %s Дела: %s. Связи: %s.",
		c.Name, c.ID, c.Role, c.Hook, c.Appearance, c.Personality, c.Speech, c.Motivation, c.Fears, c.Secret,
		strings.Join(c.Agenda, "; "), strings.Join(rel, "; "))
}
