// Where each card lies on the screen edge (Desk.tsx).

/** One finished answer as GET /desk returns it (StarscreamCore/Desk.swift). */
export type DeskCard = {
    tool: string; session: string; project: string; turn: string; at: string;
    title: string; question: string; answer: string; model: string | null; colour: string;
    event: 'completed' | 'input_needed' | 'failed';
    /** What the card can do; `draft` fills the app's own prompt, and the user sends it there. */
    can: ('open' | 'reply' | 'draft')[];
    /** A tool call that waits for the user: questions, or one request to allow or deny. */
    ask?: { id: string; name?: string; text?: string; questions?: AskedQuestion[] };
    /** Only a Sutragana card has these: its project id, and whether the turn has a reply already. */
    project_id?: string; replied?: boolean;
    /** Only a test card has these (samples.ts). */
    sample?: true; read?: boolean;
};
type AskedQuestion = { question: string; header?: string; options?: { label: string; description?: string }[]; multiSelect?: boolean };

/** Claude Code's questions in the shape of the question card (AnswerControls.tsx). */
export const cardQuestions = (asked: AskedQuestion[]) =>
    asked.map((q) => ({ header: q.header ?? '', question: q.question, options: q.options ?? [], multi: !!q.multiSelect }));
/** The answers by question, as Claude Code takes them. The notes have no field of their own, so they follow the last answer. */
export const answersOf = (asked: AskedQuestion[], lines: string[], notes: string) =>
    Object.fromEntries(asked.map((q, i) => [q.question, lines[i] + (notes && i === asked.length - 1 ? `\nNotes: ${notes}` : '')]));
/** The part of a closed card in sight runs from `y` to `end`, the card's lower edge. Its top may lie higher, under another card. */
export type Placed = { card: DeskCard; y: number; end: number };
export type Pile = { project: string; y: number; cards: Placed[] };
export type Box = { x: number; y: number; w: number; h: number };

export type Size = { w: number; h: number };
/** The part of an open card's edge that a drag moves: left, top, bottom, or a left corner. The right side stays at the screen edge. */
export const EDGES = ['l', 't', 'b', 'lt', 'lb'] as const;
export type Edge = typeof EDGES[number];

/** The looks of a card (desk.css). The settings window picks one (Settings.swift, Look). */
export const LOOKS = ['cockpit', 'conversation', 'bento', 'glass'] as const;
export type Look = typeof LOOKS[number];
export const lookOf = (name: unknown): Look => LOOKS.find((look) => look === name) ?? LOOKS[0];

/** INSET is the gap around and between the tiles of a card. */
export const BAND = 64, INSET = 8, PEEK = BAND + INSET + 2, GRIP = 8;
export const START: Size = { w: 500, h: 640 };
const LEAST: Size = { w: 320, h: 260 };
// SIDE is the gap right of an open card plus the room its glow needs on the left.
const CHIP = 26, GAP = 20, TOP = 14, EDGE = 12, RIGHT = 16, SIDE = RIGHT + 56;
/** What the sign and the logo take from the ends of the band, margins included. A question shorter than SHORT says too little. */
const SIGN = 36, LOGO = 40, SHORT = 90;

const clamp = (x: number, low: number, high: number) => Math.max(low, Math.min(Math.max(low, high), x));

/** The height of a closed card: a share of the screen, which the user sets (Settings.swift, closedHeight). */
export const SHARE = 1 / 6;
export const restHeight = (height: number, share = SHARE) => Math.round(height * share);
export const shareOf = (value: unknown) => clamp(Number(value) || SHARE, 0.08, 0.4);
/** One reply of one session: a newer reply of that session is a new stamp. */
export const stamp = (c: DeskCard) => `${c.tool}:${c.session}@${c.at}`;
/** Sub-agents of one session can ask at the same time, so an ask has its own card. */
export const cardKey = (c: DeskCard) => `${c.tool}:${c.session}${c.ask ? `:${c.ask.id}` : ''}`;

/** The open card's heading and the words after the model. A session is often named after its question, which the band shows already,
 *  so the project leads there. No word shows twice. */
export function heading(c: DeskCard, app: string): { title: string; place: string[] } {
    const plain = (s: string) => s.replace(/(…|\.\.\.)$/, '').replace(/\s+/g, ' ').trim().toLowerCase();
    const title = plain(c.title) && !plain(c.question).startsWith(plain(c.title)) ? c.title : c.project;
    const said = new Set([plain(title)]);
    return { title, place: [c.project, app].filter((word) => !said.has(plain(word)) && said.add(plain(word))) };
}

/** The cards in one pile per project. The order does not depend on time, so a new answer never moves a card to another pile.
 *  Every card keeps its height. On a crowded edge they overlap more, and then the piles overlap too. */
export function piles(cards: DeskCard[], height: number, rest = restHeight(height)): Pile[] {
    const projects = [...new Set(cards.map((c) => c.project))].sort();
    const behind = cards.length - projects.length, fronts = projects.length - 1;
    // What the chips and the gaps leave for the cards.
    const free = height - 24 - projects.length * (CHIP + GAP);
    // Each card lies under the one above it, so its lower end stays in sight, where the logo and the first words are.
    // The first card shows whole and the others share the rest alike: `slot` of a card behind another, `front` of the first card of a later pile.
    // With too many cards for that, the first one loses its top as well.
    const least = Math.max(10, Math.min(34, free / Math.max(1, cards.length)));
    const part = (room: number, among: number, most: number) => Math.max(least, Math.min(most, room / Math.max(1, among)));
    const slot = part(free - rest, cards.length - 1, rest * 0.85);
    const front = part(free - rest - behind * slot, fronts, rest);
    const first = part(free - behind * slot - fronts * front, 1, rest);
    let y = TOP;
    return projects.map((project, p) => {
        const lead = p ? front : first;
        const mine = cards.filter((c) => c.project === project).sort((a, b) => cardKey(a) < cardKey(b) ? -1 : 1);
        const top = y + CHIP;
        const pile = { project, y, cards: mine.map((card, i) => ({ card, y: i ? top + lead + (i - 1) * slot : top, end: top + lead + i * slot })) };
        y = top + lead + slot * (mine.length - 1) + GAP;
        return pile;
    });
}

/** The box of an open card of this size, inside the page. `top` is where a resize left it. */
export function openBox(y: number, width: number, height: number, size: Size = START, top: number | null = null): Box {
    const w = clamp(size.w, LEAST.w, width - PEEK - SIDE), h = clamp(size.h, LEAST.h, height - 2 * EDGE);
    return { x: width - PEEK - RIGHT - w, y: clamp(top ?? y - 40, EDGE, height - h - EDGE), w, h };
}

/** The open card's box after its edge moved by dx, dy. The opposite side stays where it is. */
export function resizeBox(box: Box, edge: Edge, dx: number, dy: number, width: number, height: number): Box {
    const right = box.x + box.w, bottom = box.y + box.h;
    let { y, w, h } = box;
    if (edge.includes('l')) w = clamp(w - dx, LEAST.w, width - PEEK - SIDE);
    if (edge.includes('b')) h = clamp(h + dy, LEAST.h, height - EDGE - y);
    if (edge.includes('t')) { h = clamp(h - dy, LEAST.h, bottom - EDGE); y = bottom - h; }
    return { x: right - w, y, w, h };
}

/** The band of a card of which `seen` of its `height` px are in sight: how much of it `shows`, how long its turned question may `run`,
 *  and where the `logo` lies. The logo always stays at the lower end. On a crowded edge the sign moves down beside it, so the question keeps the room. */
export function bandFit(seen: number, height: number): { shows: number; run: number; logo: 'end' | 'beside' } {
    // The tilted card that covers this one reaches up to 6 px below its own end.
    const shows = Math.round(seen >= height ? height - 2 * INSET : seen - INSET - 6), long = shows - SIGN - LOGO;
    if (long >= SHORT) return { shows, run: long, logo: 'end' };
    const run = shows - SIGN - 4;
    return { shows, run: run < 28 ? 0 : run, logo: 'beside' };
}

/** A closed glass card starts just under the card that covers it, which ends `next` px above this one's end, because glass shows what lies under it.
 *  `under` is the part above that card's edge: as long as its round corner, so no gap shows there. */
export function glassHeight(rest: number, next = Infinity): { low: number; under: number } {
    const low = Math.round(Math.min(rest, next + 28));
    return { low, under: Math.max(0, Math.round(low - next)) };
}

/** The outline of selected text as one SVG path. The lines of a paragraph touch and share an outline; it runs 3 px outside the text. */
export function outline(rects: Box[]): string {
    const lines: Box[] = [];
    for (const r of rects.filter((x) => x.w > 0 && x.h > 0).sort((a, b) => a.y - b.y || a.x - b.x)) {
        const line = lines.at(-1), mid = r.y + r.h / 2;
        if (!line || mid > line.y + line.h || mid < line.y) { lines.push({ ...r }); continue; }
        const right = Math.max(line.x + line.w, r.x + r.w), bottom = Math.max(line.y + line.h, r.y + r.h);
        line.x = Math.min(line.x, r.x);
        line.y = Math.min(line.y, r.y);
        line.w = right - line.x;
        line.h = bottom - line.y;
    }
    const blocks: Box[][] = [];
    for (const l of lines) {
        const line = { x: l.x - 3, y: l.y - 3, w: l.w + 6, h: l.h + 6 }, above = blocks.at(-1)?.at(-1);
        const joins = above && line.y - above.y - above.h < l.h * 0.9 - 6 && line.x < above.x + above.w && above.x < line.x + line.w;
        if (!joins) { blocks.push([line]); continue; }
        // Two lines meet halfway, so they neither overlap nor leave a gap.
        const meet = (above.y + above.h + line.y) / 2;
        above.h = meet - above.y;
        line.h += line.y - meet;
        line.y = meet;
        blocks.at(-1)!.push(line);
    }
    return blocks.map((block) => rounded([
        ...block.flatMap((b) => [[b.x + b.w, b.y], [b.x + b.w, b.y + b.h]]),
        ...[...block].reverse().flatMap((b) => [[b.x, b.y + b.h], [b.x, b.y]]),
    ])).join('');
}

/** A closed path through the points, with corners of at most 6 px. */
function rounded(points: number[][]): string {
    const same = (a: number[], b: number[]) => Math.hypot(a[0] - b[0], a[1] - b[1]) < 0.5;
    const at = points.filter((p, i) => !same(p, points.at(i - 1)!));
    const n = (x: number) => +x.toFixed(2);
    return at.map((p, i) => {
        const near = (q: number[]) => {
            const far = Math.hypot(q[0] - p[0], q[1] - p[1]), r = Math.min(6, far / 2) / far;
            return `${n(p[0] + (q[0] - p[0]) * r)} ${n(p[1] + (q[1] - p[1]) * r)}`;
        };
        return `${i ? 'L' : 'M'}${near(at.at(i - 1)!)}Q${n(p[0])} ${n(p[1])} ${near(at[(i + 1) % at.length])}`;
    }).join('') + 'Z';
}

/** When a new card pulses, 0..1 of a beat: a step after the card above it, or midway in the wider gap between its two neighbours. */
export function beat(above?: number, below?: number): number {
    const turn = (x: number) => ((x % 1) + 1) % 1, STEP = 0.2;
    if (above === undefined) return below === undefined ? 0 : turn(below - STEP);
    if (below === undefined) return turn(above + STEP);
    const gap = turn(below - above) || 1;
    return gap >= 0.5 ? turn(above + gap / 2) : turn(below + (1 - gap) / 2);
}

/** The card the pointer asks for: the open card while the pointer is on it, else the card at that height of the edge. */
export function cardAt(point: { x: number; y: number } | null, placed: Placed[], open: string | null, box: Box | null, width: number): string | null {
    if (!point) return null;
    if (open && box && point.x >= box.x - GRIP && point.x < box.x + box.w + GRIP && point.y >= box.y - GRIP && point.y < box.y + box.h + GRIP) return open;
    if (point.x < width - PEEK - 12) return null;
    const hit = placed.find((p) => point.y >= p.y - 4 && point.y < p.end);
    return hit ? cardKey(hit.card) : null;
}

/** How a card landed, from its session id, so it lies the same way after a reload: -1..1, never nearly straight. */
export function lean(session: string): number {
    let hash = 7;
    for (const ch of session) hash = Math.imul(hash ^ ch.charCodeAt(0), 0x01000193) >>> 0;
    return (hash & 1 ? 1 : -1) * (0.45 + 0.55 * ((hash >>> 8) % 100) / 100);
}
