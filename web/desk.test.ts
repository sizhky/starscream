// Where the cards lie (desk.ts). Run: make test
import { test } from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { answersOf, bandFit, beat, cardAt, cardKey, cardQuestions, glassHeight, GRIP, heading, lean, LOOKS, openBox, outline, PEEK, piles, resizeBox, restHeight, stamp, START, type DeskCard } from './desk.ts';
import { outside, placedAt, type Pane } from './glass.ts';
import { onDesk, samples } from './samples.ts';

const card = (session: string, project: string, at = '1'): DeskCard =>
    ({ tool: 'sutragana', session, project, turn: 't', at, title: session, question: 'q', answer: 'a', model: 'opus', colour: '#9a244f', event: 'completed', can: ['open', 'reply'] });

test('cards pile by project, and a newer answer moves no card', () => {
    const before = piles([card('b', 'x'), card('a', 'x'), card('c', 'w')], 900);
    assert.deepEqual(before.map((p) => [p.project, p.cards.map((c) => c.card.session)]), [['w', ['c']], ['x', ['a', 'b']]]);
    const after = piles([card('a', 'x', '2'), card('c', 'w'), card('b', 'x')], 900);
    assert.deepEqual(after.map((p) => p.cards.map((c) => [c.card.session, c.y])), before.map((p) => p.cards.map((c) => [c.card.session, c.y])));
    assert.notEqual(stamp(card('a', 'x', '2')), stamp(card('a', 'x')));
});

test('a closed card shows a sixth of the screen height while there is room', () => {
    for (const height of [860, 1400]) {
        const [one] = piles([card('a', 'x')], height)[0].cards;
        assert.equal(one.end - one.y, restHeight(height));
        assert.equal(restHeight(height), Math.round(height / 6));
    }
});

test('a crowded edge makes the cards overlap, and all but the first show the same part', () => {
    const many = Array.from({ length: 9 }, (_, i) => card(`s${i}`, `p${i % 2}`)), rest = restHeight(1400, 0.4);
    const placed = piles(many, 1400, rest).flatMap((p) => p.cards), seen = placed.map((c) => Math.round(c.end - c.y));
    assert.equal(rest, 560);
    assert.equal(seen.shift(), rest);
    assert.ok(new Set(seen).size === 1 && seen[0] < rest && placed.at(-1)!.end <= 1400);
});

test('twenty cards in five projects fit a laptop screen, each with room for the pointer', () => {
    const all = piles(Array.from({ length: 20 }, (_, i) => card(`s${i}`, `p${i % 5}`)), 860);
    assert.ok(all.at(-1)!.cards.at(-1)!.end <= 860);
    assert.ok(all.every((p) => p.cards.every((c) => c.end - c.y >= 28)));
});

test('the pointer opens a card only at the edge, and keeps it open anywhere on it', () => {
    const placed = piles([card('a', 'x'), card('b', 'x')], 900)[0].cards, [a, b] = placed, box = openBox(a.y, 500, 900);
    assert.equal(cardAt({ x: 495, y: a.y + 5 }, placed, null, null, 500), cardKey(a.card));
    assert.equal(cardAt({ x: 495, y: b.y + 5 }, placed, null, null, 500), cardKey(b.card));
    assert.equal(cardAt({ x: 300, y: a.y + 5 }, placed, null, null, 500), null);
    assert.equal(cardAt({ x: 300, y: b.y + 5 }, placed, cardKey(a.card), box, 500), cardKey(a.card));
    assert.equal(cardAt(null, placed, cardKey(a.card), box, 500), null);
    assert.ok(box.x >= 0 && box.x + box.w < 500 - PEEK && box.y >= 12 && box.y + box.h <= 888);
});

test('every card takes the shared size, and a drag keeps the far side still', () => {
    const box = openBox(300, 1000, 1400);
    assert.deepEqual([box.w, box.h], [START.w, START.h]);
    const wide = resizeBox(box, 'lb', -150, 90, 1000, 1400);
    assert.deepEqual([wide.w, wide.h, wide.y, wide.x + wide.w], [START.w + 150, START.h + 90, box.y, box.x + box.w]);
    const tall = resizeBox(box, 't', 0, -60, 1000, 1400);
    assert.deepEqual([tall.w, tall.h, tall.y + tall.h], [START.w, START.h + 60, box.y + box.h]);
    assert.deepEqual(openBox(300, 1000, 1400, tall, tall.y), tall);
    assert.equal(openBox(900, 1000, 1400, wide).w, wide.w);
    for (const edge of ['l', 't', 'b', 'lt', 'lb'] as const) for (const by of [-5000, 5000]) {
        const b = resizeBox(box, edge, by, by, 1000, 1400);
        assert.ok(b.x >= 0 && b.y >= 12 && b.y + b.h <= 1388 && b.w >= 320 && b.h >= 260, `${edge} ${by}`);
    }
});

test('the pointer keeps the card open on a grip that lies outside it', () => {
    const placed = piles([card('a', 'x')], 900)[0].cards, key = cardKey(placed[0].card), box = openBox(placed[0].y, 1000, 900);
    assert.equal(cardAt({ x: box.x - GRIP + 1, y: box.y + 50 }, placed, key, box, 1000), key);
    assert.equal(cardAt({ x: box.x - GRIP - 1, y: box.y + 50 }, placed, key, box, 1000), null);
});

test('neighbours pulse at different moments, also when a card lands between them', () => {
    const apart = (a: number, b: number) => Math.min(Math.abs(a - b), 1 - Math.abs(a - b));
    const row = [beat()];
    for (let i = 1; i < 8; i++) row.push(beat(row[i - 1]));
    for (let i = 1; i < 8; i++) {
        assert.ok(apart(row[i], row[i - 1]) > 0.15);
        const between = beat(row[i - 1], row[i]);
        assert.ok(apart(between, row[i - 1]) > 0.15 && apart(between, row[i]) > 0.15);
    }
    assert.ok(apart(beat(undefined, 0.1), 0.1) > 0.15);
    assert.ok(apart(beat(0.3, 0.3), 0.3) > 0.4);
});

test('a crowded band moves the sign beside the logo, so the question still shows', () => {
    const rest = restHeight(1400);
    assert.deepEqual(bandFit(20, rest), { shows: 6, run: 0, logo: 'beside' });
    assert.deepEqual(bandFit(103, 560), { shows: 89, run: 49, logo: 'beside' });
    assert.equal(bandFit(rest, rest).logo, 'end');
    assert.ok(bandFit(rest, rest).run > 130 && bandFit(restHeight(950), restHeight(950)).run > 60);
});

test('the glow lies outside every glass card, also where two cards overlap', () => {
    const pane = (y: number, h: number, turn = 0): Pane => ({ id: `${y}`, role: 'sheet', x: 80, y, w: 40, h, radius: 0, turn });
    assert.equal(outside([], 100, 50), 'M0 0H100V50H0Z');
    assert.equal(outside([pane(20, 20), pane(30, 20)], 100, 50), 'M0 0H100V10H0ZM0 10H60V40H0ZM0 40H100V50H0Z');
    assert.equal(outside([{ ...pane(20, 20), role: 'band' }], 100, 50), 'M0 0H100V50H0Z');
    assert.ok(outside([pane(25, 20, 6)], 100, 50).split('M').length > 4);  // A turned card has a slanted edge.
});

test('the menu of the app names the same looks', () => {
    const swift = readFileSync(new URL('../Sources/Starscream/Settings.swift', import.meta.url), 'utf8');
    assert.deepEqual(swift.match(/enum Look[^{]*\{\s*case ([^\n]+)/)?.[1].split(', '), [...LOOKS]);
});

test('two asks of one session have two cards, and answers go back by question', () => {
    const ask = (id: string) => ({ ...card('a', 'x'), ask: { id } });
    assert.notEqual(cardKey(ask('1')), cardKey(ask('2')));
    const asked = [{ question: 'Which?', header: 'Pick', options: [{ label: 'A' }], multiSelect: true }, { question: 'Why?' }];
    assert.deepEqual(cardQuestions(asked)[0], { header: 'Pick', question: 'Which?', options: [{ label: 'A' }], multi: true });
    assert.deepEqual(answersOf(asked, ['A, B', 'So'], 'soon'), { 'Which?': 'A, B', 'Why?': 'So\nNotes: soon' });
});

test('a card lands crooked, and the same way each time', () => {
    for (const id of ['a', '0704pk6b', 'db0683e3']) {
        assert.equal(lean(id), lean(id));
        assert.ok(Math.abs(lean(id)) >= 0.45 && Math.abs(lean(id)) <= 1);
    }
});

test('the heading says nothing twice', () => {
    const at = (title: string, question: string, project: string, app: string) => heading({ ...card('a', project), title, question }, app);
    assert.deepEqual(at('Build', 'Why?', 'vyasa', 'Sutragana'), { title: 'Build', place: ['vyasa', 'Sutragana'] });
    assert.deepEqual(at('sup', 'sup', 'sutragana', 'Codex'), { title: 'sutragana', place: ['Codex'] });
    assert.deepEqual(at('Plan the search…', 'Plan the  search across snapshots', 'vyasa', 'Claude Code'), { title: 'vyasa', place: ['Claude Code'] });
    assert.deepEqual(at('Build', 'Why?', 'sutragana', 'Sutragana'), { title: 'Build', place: ['sutragana'] });
});

test('a closed glass card starts just under the card that covers it', () => {
    assert.deepEqual(glassHeight(560, 120), { low: 148, under: 28 });
    assert.deepEqual(glassHeight(200, 190), { low: 200, under: 10 });
    assert.deepEqual(glassHeight(200, 260), { low: 200, under: 0 });
    assert.deepEqual(glassHeight(200), { low: 200, under: 0 });
});

test('one outline runs around the lines of a paragraph, and another paragraph gets its own', () => {
    const line = (x: number, y: number, w: number) => ({ x, y, w, h: 16 });
    const starts = (d: string) => d.split('M').length - 1;
    assert.equal(outline([]), '');
    assert.equal(starts(outline([line(50, 10, 40), { x: 90, y: 11, w: 60, h: 14 }])), 1);  // Two pieces of one line.
    assert.equal(starts(outline([line(50, 10, 100), line(10, 34, 80)])), 1);
    assert.equal(starts(outline([line(50, 10, 100), line(10, 90, 80)])), 2);
    assert.equal(starts(outline([line(200, 10, 50), line(10, 34, 80)])), 2);  // Joined lines without a shared part would cross.
    const all = outline([line(50, 10, 100), line(10, 34, 80)]).match(/-?[\d.]+/g)!.map(Number);
    const xs = all.filter((_, i) => i % 2 === 0), ys = all.filter((_, i) => i % 2);
    assert.deepEqual([Math.min(...xs), Math.max(...xs), Math.min(...ys), Math.max(...ys)], [7, 153, 7, 53]);
});

test('the test cards cover every client, event and way to answer', () => {
    const cards = samples('5'), has = (is: (c: DeskCard) => unknown) => assert.ok(cards.some(is), String(is));
    assert.deepEqual([...new Set(cards.map((c) => c.tool))].sort(), ['claude-code', 'claude-desktop', 'codex', 'codex-desktop', 'sutragana']);
    assert.deepEqual([...new Set(cards.map((c) => c.event))].sort(), ['completed', 'failed', 'input_needed']);
    has((c) => c.ask?.questions?.some((q) => q.multiSelect));
    has((c) => c.ask?.name);
    has((c) => c.event === 'input_needed' && !c.ask);
    has((c) => c.can.includes('draft'));
    has((c) => c.can.length === 1 && !c.ask);
    has((c) => c.read);
    assert.ok(cards.every((c) => c.sample && c.at <= cards[0].at));
    assert.equal(new Set(cards.map(cardKey)).size, cards.length);
    assert.notEqual(stamp(cards[0]), stamp(samples('6')[0]));
    const real = { ...cards[0], sample: undefined, session: 'real' }, first = onDesk([real, ...cards], []);
    assert.deepEqual(first, [real, ...cards.slice(0, 3)]);
    assert.deepEqual(new Set(first.slice(1).map((c) => c.event)), new Set(['completed', 'input_needed', 'failed']));
    assert.deepEqual(onDesk(cards, [stamp(cards[1])]), [cards[0], cards[2], cards[3]]);
});

test('a pane follows the turn of its card', () => {
    const quarter = { a: 0, b: 1, c: -1, d: 0, e: 100, f: 20 };
    assert.deepEqual(placedAt(quarter, { x: 0, y: 50 }, 10, 50), { x: 100, y: 80 });
});
