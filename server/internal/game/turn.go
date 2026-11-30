package game

import (
	"context"
	"fmt"
	"math/rand/v2"
	"slices"
	"strings"

	"github.com/anthropics/anthropic-sdk-go/v2"
)

// One move of the player goes in passes (owner's design, 2026-11-30), not in one go:
//
//  1. vectors: for everyone near who reacts, two or three clearly different ways to behave,
//     each with a weight, and the possible outcomes of the hero's attempt;
//  2. dice: the server rolls between them by weight, behind the scenes; the model does not choose;
//  3. crossing: what fell out meets each other and the hero's act: the plan of the scene
//     and every change to the world;
//  4. painting: the plan becomes the text the player reads, in the book's language, with speech.

type option struct {
	What   string `json:"what"`
	Weight int    `json:"weight"`
}

type vectorsAnswer struct {
	Outcome struct {
		Uncertain bool     `json:"uncertain"`
		Options   []option `json:"options"`
	} `json:"outcome"`
	People []struct {
		ID      string   `json:"id"`
		Options []option `json:"options"`
	} `json:"people"`
}

// pick is what the dice chose for one person, or for the outcome.
type pick struct {
	Who      string // "outcome" or a character id
	Name     string
	What     string
	Roll, Of int
	Passed   []string // what did not fall out
}

func (p pick) line() string {
	if p.Of == 0 {
		return fmt.Sprintf("%s: %s", p.Name, p.What)
	}
	return fmt.Sprintf("%s: выпало %d из %d → %s", p.Name, p.Roll, p.Of, p.What)
}

type crossAnswer struct {
	Beats          []string    `json:"beats"`
	Minutes        int         `json:"minutes"`
	PlayerLocation string      `json:"player_location"`
	Condition      string      `json:"condition"`
	NPCs           []npcUpdate `json:"npcs"`
	InventoryAdd   []string    `json:"inventory_add"`
	InventoryDrop  []string    `json:"inventory_remove"`
	Learned        []string    `json:"learned"`
	Reputation     []Rumor     `json:"reputation"`
	Died           bool        `json:"died"`
	SavePoint      bool        `json:"save_point"`
}

type paintAnswer struct {
	Narration string `json:"narration"`
	Wake      string `json:"wake"`
}

type npcUpdate struct {
	ID       string `json:"id"`
	Location string `json:"location"`
	Doing    string `json:"doing"`
	Mood     string `json:"mood"`
	Attitude int    `json:"attitude"`
	Remember string `json:"remember"`
	Gone     bool   `json:"gone"`
}

func (e *Engine) turn(ctx context.Context, s *State, input string) error {
	scene := e.scene(s)
	var v vectorsAnswer
	if err := e.ask(ctx, "vectors", vectorsTask(scene, input), vectorsSchema, anthropic.BetaOutputConfigEffortLow, &v); err != nil {
		return err
	}
	picks := e.roll(v)
	var c crossAnswer
	if err := e.ask(ctx, "crossing", crossTask(scene, input, picks), crossSchema, anthropic.BetaOutputConfigEffortLow, &c); err != nil {
		return err
	}
	var p paintAnswer
	if err := e.ask(ctx, "painting", e.paintTask(s, input, c), paintSchema, anthropic.BetaOutputConfigEffortMedium, &p); err != nil {
		return err
	}
	var rolls []string
	for _, pk := range picks {
		rolls = append(rolls, pk.line())
	}
	s.Rolls = lastN(append(s.Rolls, ClockAt(s.Minute)+" «"+truncate(input, 60)+"»: "+strings.Join(rolls, "; ")), 40)
	e.log.Info("dice", "rolls", strings.Join(rolls, " | "))

	s.add("player", input)
	s.Minute += max(c.Minutes, 1)
	if c.Died {
		s.add("dream", p.Narration)
		s.restore()
		wake := p.Wake
		if strings.TrimSpace(wake) == "" {
			wake = "Ты вздрагиваешь и просыпаешься. Сердце колотится, во рту горько: это был лишь дурной сон, посланный, видно, недобрым богом."
		}
		s.add("narration", wake)
		return nil
	}
	s.add("narration", p.Narration)
	if e.bible.Place(c.PlayerLocation) != nil {
		s.Player.Location = c.PlayerLocation
	}
	if c.Condition != "" {
		s.Player.Condition = c.Condition
	}
	for _, drop := range c.InventoryDrop {
		s.Player.Inventory = slices.DeleteFunc(s.Player.Inventory, func(it string) bool { return strings.EqualFold(it, drop) })
	}
	s.Player.Inventory = append(s.Player.Inventory, c.InventoryAdd...)
	s.Player.Knows = append(s.Player.Knows, c.Learned...)
	s.Player.spread(c.Reputation)
	e.applyNPCs(s, c.NPCs)
	if c.SavePoint {
		s.save()
	}
	return nil
}

// roll throws the dice: one roll for the outcome when it is uncertain, one for each person.
func (e *Engine) roll(v vectorsAnswer) []pick {
	var picks []pick
	if v.Outcome.Uncertain && len(v.Outcome.Options) > 1 {
		picks = append(picks, e.rollOne("outcome", "Исход действия героя", v.Outcome.Options))
	} else if len(v.Outcome.Options) > 0 {
		picks = append(picks, pick{Who: "outcome", Name: "Исход действия героя", What: v.Outcome.Options[0].What})
	}
	for _, p := range v.People {
		c := e.bible.Character(p.ID)
		if c == nil || len(p.Options) == 0 {
			continue
		}
		picks = append(picks, e.rollOne(p.ID, c.Name, p.Options))
	}
	return picks
}

func (e *Engine) rollOne(who, name string, options []option) pick {
	total := 0
	for _, o := range options {
		total += max(o.Weight, 1)
	}
	roll := e.dice(total) + 1
	at := roll
	chosen := 0
	for i, o := range options {
		at -= max(o.Weight, 1)
		if at <= 0 {
			chosen = i
			break
		}
	}
	p := pick{Who: who, Name: name, What: options[chosen].What, Roll: roll, Of: total}
	for i, o := range options {
		if i != chosen {
			p.Passed = append(p.Passed, o.What)
		}
	}
	return p
}

func (e *Engine) applyNPCs(s *State, updates []npcUpdate) {
	for _, u := range updates {
		n := s.NPCs[u.ID]
		if n == nil || e.bible.Character(u.ID) == nil {
			continue
		}
		if e.bible.Place(u.Location) != nil {
			n.Location = u.Location
		}
		if u.Doing != "" {
			n.Doing = u.Doing
		}
		if u.Mood != "" {
			n.Mood = u.Mood
		}
		n.Attitude = min(max(u.Attitude, -5), 5)
		if u.Remember != "" {
			n.Memory = append(n.Memory, u.Remember)
			if len(n.Memory) > 6 {
				n.Memory = n.Memory[len(n.Memory)-6:]
			}
		}
		n.Gone = n.Gone || u.Gone
	}
}

// scene is everything the passes need to know about this moment.
func (e *Engine) scene(s *State) string {
	var t strings.Builder
	w := func(format string, args ...any) { fmt.Fprintf(&t, format, args...) }
	w("Сейчас: %s (игровая минута %d).\n%s\n", s.Clock(), s.Minute, e.canonNow(s))
	w("\nГерой: %s. При себе: %s.\n", s.Player.Condition, strings.Join(s.Player.Inventory, ", "))
	if len(s.Player.Knows) > 0 {
		w("Игрок уже узнал (о себе и о мире): %s\n", strings.Join(lastN(s.Player.Knows, 15), "; "))
	}
	if len(s.Player.Reputation) > 0 {
		w("Молва о герое: %s\n", reputationLine(s.Player.Reputation))
	}
	if p := e.bible.Place(s.Player.Location); p != nil {
		var ways []string
		for _, c := range p.Connections {
			ways = append(ways, e.bible.PlaceName(c.To)+" ("+c.To+"): "+c.How)
		}
		w("\nМесто: %s (%s). %s %s\nПути отсюда: %s\n", p.Name, p.ID, p.Description, p.Senses, strings.Join(ways, "; "))
	}
	w("\nРядом с героем:\n")
	here := e.present(s)
	if len(here) == 0 {
		w("никого\n")
	}
	for i, c := range here {
		n := s.NPCs[c.ID]
		if i >= 18 {
			w("- ещё здесь: %s (%s), к герою %+d\n", c.Name, c.ID, n.Attitude)
			continue
		}
		w("- %s\n  Сейчас: %s; настроение: %s; к герою: %+d; помнит: %s\n", c.profile(), or(n.Doing, "—"), or(n.Mood, "—"), n.Attitude, or(strings.Join(n.Memory, "; "), "—"))
	}
	if len(s.Rumors) > 0 {
		w("\nВести и слухи, дошедшие сюда: %s\n", strings.Join(lastN(s.Rumors, 5), "; "))
	}
	if len(s.World) > 0 {
		w("\nЧто недавно случилось в мире за кадром (игрок этого не видел, это фон): %s\n", strings.Join(lastN(s.World, 6), "; "))
	}
	w("\nПоследние ходы:\n")
	for _, en := range lastN(s.Log, 10) {
		w("[%s] %s\n", en.Kind, en.Text)
	}
	return t.String()
}

func vectorsTask(scene, input string) string {
	return "Задача: проход 1 из 3 — векторы. Ничего не пиши художественно, только суть.\n\n" + scene +
		"\nИгрок: «" + input + "»\n\n" +
		"people — для каждого, кто рядом и заметно отзовётся на действие героя или сам действует в эту минуту (обычно 1–4, не больше 6), " +
		"дай 2–3 вектора поведения: конкретно, что он сделает и что скажет по сути, по своему характеру, мотивам, отношению к герою и молве. " +
		"Векторы различаются направлением, а не оттенком. Если персонаж способен на неприятное (насмешка, ложь, угроза, требование платы, донос, удар, " +
		"холодное равнодушие), хотя бы один вектор — неприятный. weight 1–10 — насколько это в его характере сейчас.\n" +
		"outcome — если исход действия героя не очевиден, uncertain=true и 2–3 исхода (удача, половина, провал) с весами по трудности и его силам; " +
		"если очевиден, uncertain=false и один исход."
}

func crossTask(scene, input string, picks []pick) string {
	var t strings.Builder
	t.WriteString("Задача: проход 2 из 3 — скрещивание.\n\n" + scene + "\nИгрок: «" + input + "»\n\n")
	t.WriteString("Кубик за кадром выпал так. Это закон, выбор не меняй:\n")
	for _, p := range picks {
		t.WriteString("- " + p.line() + "\n")
	}
	t.WriteString("\nСкрести выпавшее: как эти намерения сталкиваются друг с другом и с действием героя, кто кого перебивает, что из этого выходит. " +
		"beats — план сцены по порядку, 3–8 пунктов, с сутью реплик: кто что говорит и как. " +
		"Затем все изменения мира: minutes — сколько игровых минут заняло; player_location — id места героя после хода; condition — состояние героя; " +
		"npcs — только те, кто действовал, переместился или запомнил важное, attitude — их отношение к герою теперь (если не менялось, повтори прежнее); " +
		"inventory_add и inventory_remove; learned — что игрок узнал важного, в том числе намёки о себе; " +
		"reputation — если поступок героя меняет молву у какой-то группы или места, кто и что теперь говорит, иначе пусто; " +
		"died — только если герой погиб; save_point — когда герой в безопасности: уснул, отдохнул, принят гостем.")
	return t.String()
}

func (e *Engine) paintTask(s *State, input string, c crossAnswer) string {
	var t strings.Builder
	w := func(format string, args ...any) { fmt.Fprintf(&t, format, args...) }
	w("Задача: проход 3 из 3 — раскраска.\n\nСейчас: %s. Место: %s.\n", s.Clock(), e.bible.PlaceName(s.Player.Location))
	w("Рядом: ")
	for _, ch := range e.present(s) {
		w("%s; ", ch.Name)
	}
	w("\n\nПоследние ходы:\n")
	for _, en := range lastN(s.Log, 4) {
		w("[%s] %s\n", en.Kind, en.Text)
	}
	w("\nИгрок: «%s»\n\nПлан сцены — так и было:\n", input)
	for i, b := range c.Beats {
		w("%d. %s\n", i+1, b)
	}
	w("\nРаспиши этот план для игрока: 100–250 слов, второе лицо, настоящее время, слогом книги. " +
		"Больше живой речи: реплики прямой речью, у каждого свой голос; грубые грубы, хитрые юлят, надменные надменны. " +
		"Повествование остаётся главным, не превращай текст в пьесу. Не добавляй событий сверх плана, кроме мелких подробностей. " +
		"Намёк о герое — только если он есть в плане. Не пиши за игрока его слова и решения.")
	if c.Died {
		w(" Герой в этом ходе погибает: narration описывает гибель; wake — как он просыпается в холодном поту от дурного сна там, где в последний раз был в безопасности.")
	} else {
		w(" wake оставь пустым.")
	}
	return t.String()
}

func reputationLine(r []Rumor) string {
	var parts []string
	for _, x := range r {
		parts = append(parts, x.Who+" — "+x.View)
	}
	return strings.Join(parts, "; ")
}

// --- schemas of the passes ---

var optionsSchema = map[string]any{"type": "array", "description": "2–3 варианта", "items": obj(map[string]any{
	"what":   str("что делает и говорит, по сути"),
	"weight": map[string]any{"type": "integer", "description": "1–10"},
})}

var vectorsSchema = obj(map[string]any{
	"outcome": obj(map[string]any{
		"uncertain": map[string]any{"type": "boolean"},
		"options":   optionsSchema,
	}),
	"people": map[string]any{"type": "array", "description": "кто отзовётся", "items": obj(map[string]any{
		"id":      str("id персонажа"),
		"options": optionsSchema,
	})},
})

var reputationSchema = map[string]any{"type": "array", "description": "молва о герое", "items": obj(map[string]any{
	"who":  str("группа или место: женихи, слуги дворца, Итака, свинопасы"),
	"view": str("что о герое теперь говорят"),
})}

var crossSchema = obj(map[string]any{
	"beats":            strs("план сцены по порядку, с сутью реплик"),
	"minutes":          map[string]any{"type": "integer"},
	"player_location":  str("id места героя после хода"),
	"condition":        str("состояние героя"),
	"npcs":             npcSchema,
	"inventory_add":    strs("что герой получил"),
	"inventory_remove": strs("что потерял или отдал, теми же словами, что в списке"),
	"learned":          strs("что игрок узнал важного"),
	"reputation":       reputationSchema,
	"died":             map[string]any{"type": "boolean"},
	"save_point":       map[string]any{"type": "boolean"},
})

var paintSchema = obj(map[string]any{
	"narration": str("текст хода для игрока"),
	"wake":      str("пробуждение от дурного сна, если герой погиб; иначе пусто"),
})

// dice is a fair roll from 0 to n-1; tests put their own in its place.
var defaultDice = rand.IntN
