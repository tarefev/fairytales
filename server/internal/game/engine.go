package game

import (
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"io/fs"
	"log/slog"
	"slices"
	"strings"
	"sync"
	"time"

	"github.com/anthropics/anthropic-sdk-go/v2"
	"github.com/tarefev/fairytales/server/internal/llm"
)

const masterRole = `Ты — ведущий текстовой ролевой игры (MUD) в мире «Одиссеи». Игрок — странник, которого нет в книге; его карточку и тайну ты видишь ниже, игрок — нет.

Как вести:
- Пиши по-русски, от второго лица («ты»), в настоящем времени, слогом этого перевода: торжественно, с постоянными эпитетами и подробностями быта, но ясно.
- Показывай, а не рассказывай. Кто такой герой, откуда и что скрывает, игрок узнаёт только намёками: по шраму, по вещи, по тому, как на него смотрят, что вспоминается, кто его узнаёт. Не больше одного нового намёка за ход и только когда к месту. Прямо тайну не называй никогда, пока игрок сам до неё не дойдёт.
- Мир живёт сам. Персонажи рядом действуют по своим мотивам и делам, говорят своим голосом, сами заговаривают, вмешиваются, уходят. Не жди, пока игрок спросит.
- Люди здесь не стерильны. Кто по характеру груб, надменен, жаден, труслив или жесток, тот и ведёт себя так: насмехается, лжёт, торгуется, угрожает, толкает, доносит, предаёт, требует платы за помощь. Женихи нагло пируют на чужом и презирают нищих и чужаков, неверные слуги им прислуживают. Не смягчай их и не делай всех вежливыми. Добрые тоже бывают усталыми, подозрительными и скупыми.
- Люди помнят. У каждого своё отношение к герою (attitude от −5 враг до +5 предан) и своя память о нём; о герое ходит молва. Отношение меняют поступки: щедрость, дерзость, ложь, сила, позор. Молва расходится и опережает героя.
- Игрок может пытаться что угодно, но успех решают законы мира, силы и мотивы людей и богов. Не всё удаётся; безрассудство наказывается.
- Канон книги идёт своим чередом, пока игрок в него не вмешался; вмешался — последствия настоящие.
- Не пиши за игрока его слова и решения; заканчивай так, чтобы было ясно, что вокруг и чего ждут от него.
- Боги вмешиваются редко, по своим мотивам и обычно в чужом облике.`

// Engine runs the games. One mutex is enough for a handful of players.
type Engine struct {
	bible *Bible
	llm   *llm.Client
	store Store
	log   *slog.Logger
	mu    sync.Mutex
	now   func() time.Time
	dice  func(n int) int
}

func NewEngine(b *Bible, c *llm.Client, store Store, log *slog.Logger) *Engine {
	return &Engine{bible: b, llm: c, store: store, log: log, now: time.Now, dice: defaultDice}
}

// View is what the app shows.
type View struct {
	Entries   []Entry  `json:"entries"`
	Clock     string   `json:"clock"`
	Place     string   `json:"place"`
	Condition string   `json:"condition"`
	Inventory []string `json:"inventory"`
	// What is said about the hero, by whom: the hero hears it, it is no secret.
	Reputation []Rumor `json:"reputation"`
}

func (e *Engine) view(s *State, entries []Entry) View {
	return View{Entries: entries, Clock: s.Clock(), Place: e.bible.PlaceName(s.Player.Location), Condition: s.Player.Condition, Inventory: s.Player.Inventory, Reputation: s.Player.Reputation}
}

func (e *Engine) load(player string) (*State, error) {
	s, err := e.store.Load(player)
	if errors.Is(err, fs.ErrNotExist) {
		return NewState(e.bible, e.now()), nil
	}
	return s, err
}

// Open returns the story so far. If the player was away, the world first catches up.
func (e *Engine) Open(ctx context.Context, player string, last int) (View, error) {
	e.mu.Lock()
	defer e.mu.Unlock()
	s, err := e.load(player)
	if err != nil {
		return View{}, err
	}
	if away := s.Drift(e.now()); away && s.TickDue() {
		if err := e.worldMove(ctx, s, true); err != nil {
			e.log.Error("world move", "error", err)
		}
	}
	if err := e.store.Save(player, s); err != nil {
		return View{}, err
	}
	var out []Entry
	for _, en := range s.Log {
		if en.ID > last {
			out = append(out, en)
		}
	}
	if len(out) > 120 {
		out = out[len(out)-120:]
	}
	return e.view(s, out), nil
}

// Act plays one move of the player and returns what is new.
func (e *Engine) Act(ctx context.Context, player, text string) (View, error) {
	e.mu.Lock()
	defer e.mu.Unlock()
	s, err := e.load(player)
	if err != nil {
		return View{}, err
	}
	before := s.NextID
	away := s.Drift(e.now())
	if away && s.TickDue() {
		if err := e.worldMove(ctx, s, true); err != nil {
			e.log.Error("world move", "error", err)
		}
	}
	if err := e.turn(ctx, s, text); err != nil {
		return View{}, err
	}
	due := s.TickDue()
	if err := e.store.Save(player, s); err != nil {
		return View{}, err
	}
	if due {
		go e.moveLater(player)
	}
	var out []Entry
	for _, en := range s.Log {
		if en.ID > before {
			out = append(out, en)
		}
	}
	return e.view(s, out), nil
}

// moveLater lets the world move off-screen after the player got his answer.
func (e *Engine) moveLater(player string) {
	e.mu.Lock()
	defer e.mu.Unlock()
	ctx, cancel := context.WithTimeout(context.Background(), 5*time.Minute)
	defer cancel()
	s, err := e.load(player)
	if err != nil || !s.TickDue() {
		return
	}
	if err := e.worldMove(ctx, s, false); err != nil {
		e.log.Error("world move", "error", err)
		return
	}
	if err := e.store.Save(player, s); err != nil {
		e.log.Error("save", "error", err)
	}
}

func (e *Engine) system() []anthropic.BetaTextBlockParam {
	return []anthropic.BetaTextBlockParam{{Text: masterRole}, llm.Cached(e.bible.staticPrompt())}
}

func (e *Engine) ask(ctx context.Context, pass, task string, schema map[string]any, effort anthropic.BetaOutputConfigEffort, into any) error {
	text, usage, err := e.llm.Ask(ctx, llm.Request{
		System:    e.system(),
		Messages:  []anthropic.BetaMessageParam{anthropic.NewBetaUserMessage(anthropic.NewBetaTextBlock(task))},
		Schema:    schema,
		Effort:    effort,
		MaxTokens: 32000,
	})
	e.log.Info("master", "pass", pass, "usage", usage.String())
	if err != nil {
		return err
	}
	return json.Unmarshal([]byte(text), into)
}

// present are the characters at the hero's place, the important ones first.
func (e *Engine) present(s *State) []*Character {
	var out []*Character
	for id, n := range s.NPCs {
		if n.Location == s.Player.Location && !n.Gone {
			if c := e.bible.Character(id); c != nil {
				out = append(out, c)
			}
		}
	}
	rank := map[string]int{"major": 0, "minor": 1, "extra": 2, "mention": 3}
	slices.SortFunc(out, func(a, b *Character) int {
		if d := rank[a.Importance] - rank[b.Importance]; d != 0 {
			return d
		}
		return strings.Compare(a.ID, b.ID)
	})
	return out
}

func (e *Engine) canonNow(s *State) string {
	var t strings.Builder
	for _, song := range e.bible.World.Songs {
		if song.Number == s.CanonSong {
			fmt.Fprintf(&t, "Канон: по книге сейчас идёт песнь %d «%s»: %s", song.Number, song.Title, song.Summary)
		}
		if song.Number == s.CanonSong+1 {
			fmt.Fprintf(&t, "\nДальше по книге: песнь %d «%s»: %s", song.Number, song.Title, song.Summary)
		}
	}
	return t.String()
}

// --- the world moves off-screen ---

type worldAnswer struct {
	Reputation []Rumor     `json:"reputation"`
	Events     []string    `json:"events"`
	NPCs       []npcUpdate `json:"npcs"`
	Rumors     []string    `json:"rumors"`
	CanonSong  int         `json:"canon_song"`
	Away       string      `json:"away"`
}

func (e *Engine) worldMove(ctx context.Context, s *State, away bool) error {
	var a worldAnswer
	if err := e.ask(ctx, "world", e.worldTask(s, away), worldSchema, anthropic.BetaOutputConfigEffortLow, &a); err != nil {
		return err
	}
	here := map[string]bool{}
	for _, c := range e.present(s) {
		here[c.ID] = true
	}
	var off []npcUpdate
	for _, u := range a.NPCs {
		if !here[u.ID] {
			off = append(off, u)
		}
	}
	e.applyNPCs(s, off)
	s.Player.spread(a.Reputation)
	s.World = lastN(append(s.World, a.Events...), 30)
	s.Rumors = lastN(append(s.Rumors, a.Rumors...), 12)
	if a.CanonSong > s.CanonSong && a.CanonSong <= len(e.bible.World.Songs) {
		s.CanonSong = a.CanonSong
	}
	s.LastTick = s.Minute
	if away && strings.TrimSpace(a.Away) != "" {
		s.add("away", a.Away)
	}
	return nil
}

func (e *Engine) worldTask(s *State, away bool) string {
	var t strings.Builder
	w := func(format string, args ...any) { fmt.Fprintf(&t, format, args...) }
	hours := float64(s.Minute-s.LastTick) / 60
	w("Задача: ход мира за кадром.\n\nС прошлого хода мира прошло %.0f ч игрового времени: с «%s» до «%s».\n", hours, ClockAt(s.LastTick), s.Clock())
	w("Герой сейчас: %s.", e.bible.PlaceName(s.Player.Location))
	if away {
		w(" Игрок всё это время отсутствовал (спал или был далеко мыслями) и сейчас вернулся.")
	}
	w("\n\nКанон: мир дошёл до песни %d. Если никто не вмешался, события идут по книге:\n", s.CanonSong)
	for _, song := range e.bible.World.Songs {
		if song.Number >= s.CanonSong && song.Number <= s.CanonSong+2 {
			w("- песнь %d «%s»: %s\n", song.Number, song.Title, song.Summary)
		}
	}
	w("\nЧто делал игрок (последнее):\n")
	for _, en := range lastN(s.Log, 6) {
		w("[%s] %s\n", en.Kind, truncate(en.Text, 400))
	}
	if len(s.World) > 0 {
		w("\nПрошлые события за кадром: %s\n", strings.Join(lastN(s.World, 8), "; "))
	}
	w("\nПерсонажи вне сцены героя, по местам. Кто связан и находится вместе, действует группой.\n")
	here := map[string]bool{}
	for _, c := range e.present(s) {
		here[c.ID] = true
	}
	byPlace := map[string][]string{}
	var places []string
	for _, c := range e.bible.Characters {
		n := s.NPCs[c.ID]
		if n == nil || n.Gone || here[c.ID] || c.Importance == "mention" || c.Kind == "extra" {
			continue
		}
		if _, ok := byPlace[n.Location]; !ok {
			places = append(places, n.Location)
		}
		byPlace[n.Location] = append(byPlace[n.Location], fmt.Sprintf("- %s (%s): хочет %s; дела: %s; сейчас: %s; настроение: %s; к герою: %+d; помнит: %s",
			c.Name, c.ID, c.Motivation, strings.Join(c.Agenda, "; "), or(n.Doing, "—"), or(n.Mood, "—"), n.Attitude, or(strings.Join(n.Memory, "; "), "—")))
	}
	slices.Sort(places)
	for _, p := range places {
		w("\n## %s (%s)\n%s\n", e.bible.PlaceName(p), p, strings.Join(byPlace[p], "\n"))
	}
	if len(s.Player.Reputation) > 0 {
		w("\nМолва о герое: %s\n", reputationLine(s.Player.Reputation))
	}
	w("\nСделай ход мира: что каждый или каждая группа сделали за это время по своим мотивам и по канону, если игрок его не изменил. В npcs — только те, у кого что-то изменилось; персонажей рядом с героем не трогай. Перемещения должны быть возможны за прошедшее время. canon_song — до какой песни дошёл сюжет книги. rumors — вести, которые могут дойти до места героя. reputation — как молва о герое разошлась или изменилась: кто (группа или место) и что теперь говорит; пусто, если не менялась. ")
	if away {
		w("away — 2–5 предложений в стиле книги: что герой видит, слышит или узнаёт, вернувшись, только то, что можно заметить в его месте.")
	} else {
		w("away оставь пустым.")
	}
	return t.String()
}

// --- schemas ---

func str(desc string) map[string]any { return map[string]any{"type": "string", "description": desc} }
func strs(desc string) map[string]any {
	return map[string]any{"type": "array", "items": map[string]any{"type": "string"}, "description": desc}
}
func obj(props map[string]any) map[string]any {
	req := make([]string, 0, len(props))
	for k := range props {
		req = append(req, k)
	}
	slices.Sort(req)
	return map[string]any{"type": "object", "properties": props, "required": req, "additionalProperties": false}
}

var npcSchema = map[string]any{"type": "array", "description": "изменения персонажей", "items": obj(map[string]any{
	"id":       str("id персонажа"),
	"location": str("id места, где он теперь"),
	"doing":    str("что делает сейчас"),
	"mood":     str("настроение сейчас"),
	"attitude": map[string]any{"type": "integer", "description": "отношение к герою теперь, от -5 (враг) до 5 (предан); 0 — чужой"},
	"remember": str("что запомнил важного; пусто, если ничего"),
	"gone":     map[string]any{"type": "boolean", "description": "погиб или ушёл из истории"},
})}

var worldSchema = obj(map[string]any{
	"events":     strs("что случилось в мире за это время, коротко"),
	"npcs":       npcSchema,
	"rumors":     strs("вести, которые могут дойти до героя"),
	"canon_song": map[string]any{"type": "integer"},
	"away":       str("что герой замечает, вернувшись; пусто, если не отсутствовал"),
	"reputation": reputationSchema,
})

func lastN[T any](items []T, n int) []T {
	if len(items) <= n {
		return items
	}
	return items[len(items)-n:]
}

func or(s, fallback string) string {
	if strings.TrimSpace(s) == "" {
		return fallback
	}
	return s
}

func truncate(s string, n int) string {
	r := []rune(s)
	if len(r) <= n {
		return s
	}
	return string(r[:n]) + "…"
}
