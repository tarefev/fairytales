// Command bible reads a whole book once and writes the world bible for the MUD:
// style and world (world.json), every named character with motives (characters.json)
// and background extras (extras.json).
//
//	go run ./cmd/bible -book ~/Projects/readster/books/homer/odisseya.txt -out world/odyssey
package main

import (
	"bytes"
	"context"
	"encoding/json"
	"flag"
	"fmt"
	"log"
	"os"
	"path/filepath"
	"strings"
	"sync"
	"time"

	"github.com/anthropics/anthropic-sdk-go/v2"
	"github.com/tarefev/fairytales/server/internal/llm"
)

const instructions = `Ты составляешь «библию мира» для текстовой ролевой игры (MUD) по книге, текст которой дан ниже целиком.
Игрок будет жить внутри этого мира, а персонажи будут действовать сами по своим мотивам, поэтому важны не пересказ, а то, что пригодится ведущему: кто чего хочет, кто где находится, как выглядит и звучит мир.

Правила:
- Отвечай строго JSON по заданной схеме, по-русски.
- Имена, названия и эпитеты бери как в этом переводе.
- id — латиницей в нижнем регистре через подчёркивание, без пробелов: odysseus, penelope, ithaca_palace.
- Опирайся на текст. Где книга молчит, достраивай правдоподобно в духе эпоса, но не противоречь ей.
- Пиши плотно и конкретно, без общих слов вроде «сложный персонаж».`

func main() {
	book := flag.String("book", "", "path to the book text")
	out := flag.String("out", "world/odyssey", "output folder")
	title := flag.String("title", "Гомер, «Одиссея», перевод В. А. Жуковского", "book title for the prompt")
	only := flag.String("only", "", "comma-separated steps to run: world, characters, extras, hero (default: all)")
	flag.Parse()
	text, err := os.ReadFile(*book)
	if err != nil {
		log.Fatal(err)
	}
	if err := os.MkdirAll(*out, 0o755); err != nil {
		log.Fatal(err)
	}
	c := llm.New(os.Getenv("MUD_MODEL"))
	system := []anthropic.BetaTextBlockParam{
		{Text: instructions},
		llm.Cached("Книга: " + *title + "\n\n" + string(text)),
	}
	ctx := context.Background()
	var total llm.Usage
	var mu sync.Mutex

	run := func(name, task string, schema map[string]any) {
		start := time.Now()
		log.Printf("%s: asking…", name)
		answer, u, err := c.Ask(ctx, llm.Request{
			System:    system,
			Messages:  []anthropic.BetaMessageParam{anthropic.NewBetaUserMessage(anthropic.NewBetaTextBlock(task))},
			Schema:    schema,
			Effort:    anthropic.BetaOutputConfigEffortHigh,
			MaxTokens: 128000,
		})
		mu.Lock()
		total.Add(u)
		mu.Unlock()
		if err != nil {
			log.Fatalf("%s: %v (%s)", name, err, u)
		}
		var pretty bytes.Buffer
		if err := json.Indent(&pretty, []byte(answer), "", "  "); err != nil {
			os.WriteFile(filepath.Join(*out, name+".raw.txt"), []byte(answer), 0o644)
			log.Fatalf("%s: answer is not JSON: %v", name, err)
		}
		if err := os.WriteFile(filepath.Join(*out, name+".json"), pretty.Bytes(), 0o644); err != nil {
			log.Fatal(err)
		}
		log.Printf("%s: done in %s, %s", name, time.Since(start).Round(time.Second), u)
	}

	step := func(name string) bool { return *only == "" || strings.Contains(","+*only+",", ","+name+",") }

	// First request writes the book into the cache; the next ones read it from there.
	if step("world") {
		run("world", worldTask, worldSchema)
	}
	var world struct {
		Locations []struct{ ID, Name string } `json:"locations"`
		Starts    []struct {
			Title, Situation string
			PlayerHook       string `json:"player_hook"`
		} `json:"start_options"`
	}
	raw, _ := os.ReadFile(filepath.Join(*out, "world.json"))
	if err := json.Unmarshal(raw, &world); err != nil {
		log.Fatal(err)
	}
	var ids []string
	for _, l := range world.Locations {
		ids = append(ids, l.ID+" ("+l.Name+")")
	}
	places := "\n\nМеста мира уже составлены, ссылайся на них по id: " + strings.Join(ids, ", ") + "."

	var wg sync.WaitGroup
	for _, t := range []struct {
		name, task string
		schema     map[string]any
	}{
		{"characters", charactersTask + places, charactersSchema},
		{"extras", extrasTask + places, extrasSchema},
	} {
		if !step(t.name) {
			continue
		}
		wg.Add(1)
		go func() { defer wg.Done(); run(t.name, t.task, t.schema) }()
	}
	wg.Wait()

	if step("hero") {
		var chars struct {
			Characters []struct {
				ID, Name, Role, Importance string
				Where                      string `json:"location_at_start"`
			} `json:"characters"`
		}
		raw, _ := os.ReadFile(filepath.Join(*out, "characters.json"))
		if err := json.Unmarshal(raw, &chars); err != nil {
			log.Fatal(err)
		}
		var who []string
		for _, c := range chars.Characters {
			if c.Importance != "mention" {
				who = append(who, fmt.Sprintf("%s (%s) — %s — в начале: %s", c.ID, c.Name, c.Role, c.Where))
			}
		}
		start := ""
		if len(world.Starts) > 0 {
			start = world.Starts[0].Title + ": " + world.Starts[0].Situation + " " + world.Starts[0].PlayerHook
		}
		run("hero", heroTask+"\n\nНачало игры: "+start+places+"\n\nПерсонажи: "+strings.Join(who, "; ")+".", heroSchema)
	}
	log.Printf("all done: %s", total)
	usage, _ := json.MarshalIndent(map[string]any{"model": c.Model, "usage": total, "dollars": total.Dollars(), "at": time.Now().Format(time.RFC3339)}, "", "  ")
	os.WriteFile(filepath.Join(*out, "usage.json"), usage, 0o644)
}

// --- tasks and schemas ---

const worldTask = `Составь основу мира для игры:
1. style — как звучит эта книга, чтобы ведущий писал так же: общий тон, правила повествования, правила речи персонажей, обращения, постоянные эпитеты, характерная лексика, чего избегать (современные слова и т. п.), и 8–12 коротких образцовых отрывков дословно из книги, по 2–6 строк, разных по настроению (пир, море, битва, мольба, гнев бога, встреча, описание утра).
2. locations — все места, где происходит действие или куда можно попасть: острова, города, дворцы, пещеры, хижины, корабль, Аид. Для каждого — описание, что видно, слышно и чем пахнет, связи с другими местами и как туда добираться.
3. songs — все песни по порядку: название, краткое содержание, места и персонажи.
4. world_rules — законы этого мира, которые ведущий должен соблюдать: боги и их вмешательство, гостеприимство, судьба, жертвы, плавание и время в пути, оружие, слава, что считается позором.
5. start_options — 4–6 моментов книги, с которых удобно начать игру, первый — самое начало книги.`

const charactersTask = `Перечисли ВСЕХ поименованных персонажей книги: людей, богов, нимф, чудовищ, теней в Аиде и значимых животных. Женихов Пенелопы — всех, кого книга называет по имени. Феаков, слуг, спутников Одиссея — всех названных.
Для каждого — мотивация: чего хочет прямо сейчас и в целом, чего боится, что скрывает, и agenda — 3–6 конкретных действий, которые он будет делать сам, без игрока, если мир просто идёт вперёд. Это нужно, чтобы мир жил своей жизнью.
location_at_start — где персонаж находится в момент начала книги (песнь первая), id места или "unknown".
Для главных героев пиши подробно, для упомянутых вскользь — коротко, но мотивацию и agenda дай всем.`

const extrasTask = `Придумай ровно 30 запасных второстепенных персонажей, которых нет в книге, но которые естественно живут в её мире: пастухи, рабыни, торговцы, гребцы, рыбаки, жрецы, сироты, старики, дети, чужеземцы. Они будут случайно встречаться игроку в окружении.
Распредели их по разным местам мира, чтобы в каждом обжитом месте было кого встретить. Дай каждому имя в духе эпохи, внешность, характер, манеру речи, мотивацию, agenda — что он делает сам по себе, связи с персонажами книги и hook — маленькую историю или просьбу, с которой он может обратиться к игроку.`

const heroTask = `Придумай героя игрока: странника, которого нет в книге, но который крепко вплетён в её мир. Игра начинается в самом начале книги, герой появляется на Итаке.
- name — звучное имя в духе эпохи, не из книги; epithet — постоянный эпитет к нему, как у героев книги.
- look — внешность, в которой уже спрятаны намёки на прошлое: шрам, руки, загар, выговор, походка.
- true_identity, origin, why_here, secret — кто он на самом деле, откуда, зачем на Итаке, что скрывает. Связь с событиями книги сильная, но не ломает канон с первых минут: например, уцелевший спутник Одиссея, сын павшего под Троей, беглец, вестник, человек с долгом перед кем-то из героев. Это знает только ведущий.
- skills, possessions — что умеет и что при нём; вещи тоже намекают.
- start_location — id места на Итаке, где он в начале.
- knows_him — кто из персонажей может его узнать и как.
- hint_seeds — 8–10 намёков, которые раскрывают его постепенно, от смутных к ясным, через взаимодействие с людьми и вещами, а не пересказ.
- intro — вступительная сцена: 150–250 слов, второе лицо, настоящее время, слогом книги. In medias res: герой уже посреди действия, вокруг живые люди и звуки, никаких объяснений, кто он; один-два тонких намёка; закончить так, чтобы игроку сразу было что делать.`

var heroSchema = obj(map[string]any{
	"name":           str("имя героя"),
	"epithet":        str("постоянный эпитет"),
	"look":           str("внешность с намёками"),
	"true_identity":  str("кто он на самом деле"),
	"origin":         str("откуда"),
	"why_here":       str("зачем на Итаке"),
	"secret":         str("тайна"),
	"skills":         strs("умения"),
	"possessions":    strs("вещи при себе"),
	"start_location": str("id места на Итаке"),
	"knows_him":      arr(obj(map[string]any{"id": str("id персонажа"), "how": str("как может узнать")}), "кто может узнать"),
	"hint_seeds":     strs("8–10 намёков от смутных к ясным"),
	"intro":          str("вступительная сцена"),
})

func str(desc string) map[string]any { return map[string]any{"type": "string", "description": desc} }
func strs(desc string) map[string]any {
	return map[string]any{"type": "array", "items": map[string]any{"type": "string"}, "description": desc}
}
func obj(props map[string]any) map[string]any {
	req := make([]string, 0, len(props))
	for k := range props {
		req = append(req, k)
	}
	return map[string]any{"type": "object", "properties": props, "required": req, "additionalProperties": false}
}
func arr(item map[string]any, desc string) map[string]any {
	return map[string]any{"type": "array", "items": item, "description": desc}
}
func enum(desc string, values ...string) map[string]any {
	return map[string]any{"type": "string", "enum": values, "description": desc}
}

var relationship = obj(map[string]any{"with": str("id персонажа"), "attitude": str("как относится и почему")})

var worldSchema = obj(map[string]any{
	"style": obj(map[string]any{
		"summary":          str("тон и манера книги в 3–5 предложениях"),
		"narration_rules":  strs("правила повествования для ведущего"),
		"dialogue_rules":   strs("как говорят персонажи"),
		"forms_of_address": strs("обращения: «о царица», «чужеземец» и т. п."),
		"epithets":         strs("постоянные эпитеты: «богоравный», «хитроумный», «розоперстая Эос»"),
		"vocabulary":       strs("характерные слова и обороты"),
		"avoid":            strs("чего избегать"),
		"sample_passages":  strs("8–12 дословных коротких отрывков из книги"),
	}),
	"locations": arr(obj(map[string]any{
		"id":          str("id места"),
		"name":        str("название"),
		"kind":        str("остров, дворец, пещера, хижина, корабль, загробный мир…"),
		"region":      str("к какому острову или земле относится"),
		"description": str("как выглядит"),
		"senses":      str("звуки, запахи, свет"),
		"connections": arr(obj(map[string]any{"to": str("id места"), "how": str("как добраться и сколько это занимает")}), "связи"),
		"who_lives":   str("кто здесь живёт или бывает"),
	}), "места мира"),
	"songs": arr(obj(map[string]any{
		"number":     map[string]any{"type": "integer"},
		"title":      str("название песни"),
		"summary":    str("что происходит"),
		"locations":  strs("id мест"),
		"characters": strs("имена персонажей"),
	}), "песни по порядку"),
	"world_rules": strs("законы мира"),
	"start_options": arr(obj(map[string]any{
		"id":          str("id стартовой точки"),
		"title":       str("название"),
		"song":        map[string]any{"type": "integer"},
		"situation":   str("положение дел в мире в этот момент"),
		"player_hook": str("чем занять игрока в первые минуты"),
	}), "моменты для начала игры"),
})

var charactersSchema = obj(map[string]any{
	"characters": arr(obj(map[string]any{
		"id":                str("id персонажа"),
		"name":              str("имя"),
		"aliases":           strs("другие имена, эпитеты, прозвища"),
		"kind":              enum("кто это", "mortal", "god", "nymph", "monster", "shade", "animal"),
		"importance":        enum("вес в книге", "major", "minor", "mention"),
		"status_at_start":   enum("в начале книги", "alive", "dead", "divine"),
		"role":              str("кто он в мире"),
		"appearance":        str("внешность"),
		"personality":       str("характер"),
		"speech_style":      str("как говорит, с примером реплики в духе книги"),
		"motivation":        str("чего хочет сейчас и в целом"),
		"fears":             str("чего боится"),
		"secret":            str("что скрывает или о чём молчит; пусто, если нечего"),
		"agenda":            strs("3–6 действий, которые он делает сам"),
		"relationships":     arr(relationship, "связи с другими персонажами"),
		"location_at_start": str("id места или unknown"),
		"arc":               str("что он делает по ходу книги"),
		"songs":             map[string]any{"type": "array", "items": map[string]any{"type": "integer"}, "description": "номера песен, где появляется"},
	}), "все поименованные персонажи"),
})

var extrasSchema = obj(map[string]any{
	"extras": arr(obj(map[string]any{
		"id":            str("id"),
		"name":          str("имя"),
		"occupation":    str("занятие"),
		"home":          str("id места"),
		"appearance":    str("внешность"),
		"personality":   str("характер"),
		"speech_style":  str("манера речи с примером реплики"),
		"motivation":    str("чего хочет"),
		"agenda":        strs("что делает сам по себе"),
		"relationships": arr(relationship, "связи с персонажами книги"),
		"hook":          str("история или просьба к игроку"),
	}), "ровно 30 запасных персонажей"),
})
