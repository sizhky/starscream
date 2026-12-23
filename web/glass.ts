// Where the app draws Liquid Glass under the page (Glass.swift). The page leaves those parts empty (desk.css).
import { useEffect, useLayoutEffect, useRef } from 'react';

export type Pane = { id: string; role: 'sheet' | 'band'; x: number; y: number; w: number; h: number; radius: number; turn: number; tint?: string };
type Matrix = { a: number; b: number; c: number; d: number; e: number; f: number };

/** Where a point of an element lands once the element's transform turns it around its origin. */
export function placedAt(m: Matrix, origin: { x: number; y: number }, x: number, y: number): { x: number; y: number } {
    const dx = x - origin.x, dy = y - origin.y;
    return { x: m.a * dx + m.c * dy + m.e + origin.x, y: m.b * dx + m.d * dy + m.f + origin.y };
}

/** The part of the page that no sheet covers, as an SVG path. A glow shows only there, because glass would show the glow of the next card.
 *  It goes by rows of 1 px, so sheets may overlap and turn. */
export function outside(panes: Pane[], width: number, height: number): string {
    const shapes = panes.filter((p) => p.role === 'sheet').map((p) => {
        const r = Math.min(p.radius, p.w / 2, p.h / 2), turn = p.turn * Math.PI / 180, cos = Math.cos(turn), sin = Math.sin(turn);
        const points = [[1, 1], [-1, 1], [-1, -1], [1, -1]].flatMap(([sx, sy], corner) => Array.from({ length: r ? 9 : 1 }, (_, i) => {
            const a = (corner + i / 8) * Math.PI / 2, x = sx * (p.w / 2 - r) + r * Math.cos(a), y = sy * (p.h / 2 - r) + r * Math.sin(a);
            return { x: p.x + x * cos - y * sin, y: p.y + x * sin + y * cos };
        }));
        return { points, top: Math.min(...points.map((q) => q.y)), bottom: Math.max(...points.map((q) => q.y)) };
    });
    const free = (y: number) => {
        const covered = shapes.filter((s) => s.top < y && s.bottom > y).map(({ points }) => {
            const xs = points.flatMap((a, i) => {
                const b = points[(i + 1) % points.length];
                return (a.y > y) === (b.y > y) ? [] : [a.x + (b.x - a.x) * (y - a.y) / (b.y - a.y)];
            });
            return [Math.ceil(Math.min(...xs)), Math.floor(Math.max(...xs))];
        }).sort((a, b) => a[0] - b[0]);
        const gaps: number[][] = [];
        let x = 0;
        for (const [from, to] of [...covered, [width, width]]) {
            if (from > x) gaps.push([x, Math.min(from, width)]);
            x = Math.max(x, to);
        }
        return gaps;
    };
    let path = '', start = 0, row = free(0.5);
    for (let y = 1; y <= height; y++) {
        const next = y < height ? free(y + 0.5) : [];
        if (y < height && String(next) === String(row)) continue;
        path += row.map(([a, b]) => `M${a} ${start}H${b}V${y}H${a}Z`).join('');
        start = y;
        row = next;
    }
    return path;
}

const STILL = 20;  // Frames without a change before the loop rests. A transition starts a frame or two after its render.

/** The place of a part in its card before the card moves, whatever elements lie between the two. */
function within(part: HTMLElement, host: HTMLElement) {
    let x = 0, y = 0;
    for (let el: HTMLElement | null = part; el && el !== host; el = el.offsetParent as HTMLElement | null) { x += el.offsetLeft; y += el.offsetTop; }
    return { x, y };
}

function measure(root: HTMLElement): Pane[] {
    // The app draws the first pane at the back. Each card lies under the one before it, and the chips lie on top.
    const all = (hosts: string) => [...root.querySelectorAll<HTMLElement>(hosts)];
    return [...all('.desk-card').reverse(), ...all('.desk-chip')].flatMap((host) => {
        const style = getComputedStyle(host), m = new DOMMatrixReadOnly(style.transform);
        const [ox, oy] = style.transformOrigin.split(' ').map(parseFloat), turn = Math.atan2(m.b, m.a) * 180 / Math.PI;
        const pane = (el: HTMLElement, role: Pane['role'], name: string): Pane => {
            const at = within(el, host), w = el.offsetWidth, h = el.offsetHeight;
            const mid = placedAt(m, { x: ox, y: oy }, at.x + w / 2, at.y + h / 2), round = (n: number) => Math.round(n * 100) / 100;
            return {
                id: `${host.dataset.pane}/${name}`, role, x: round(mid.x + host.offsetLeft), y: round(mid.y + host.offsetTop), w, h, turn: round(turn),
                radius: parseFloat(getComputedStyle(el).borderTopLeftRadius) || 0, ...(role === 'band' && { tint: style.getPropertyValue('--kind').trim() }),
            };
        };
        if (host.matches('.desk-chip')) return [pane(host, 'sheet', 'chip')];
        return [pane(host, 'sheet', 'sheet'), ...[...host.querySelectorAll<HTMLElement>('.desk-band')].map((el) => pane(el, 'band', 'band'))];
    });
}

/** Tells the app where the glass lies, on each frame while a card moves or changes its size, and keeps the glows (.desk-glows) off it. */
export function useGlass(on: boolean, post: ((panes: Pane[]) => void) | undefined) {
    const root = useRef<HTMLDivElement>(null);
    const wake = useRef(() => {});
    useEffect(() => {
        if (!on || !post || !root.current) return;
        let frame = 0, still = 0, last = '';
        const glows = root.current.querySelector<HTMLElement>('.desk-glows');
        const step = () => {
            const panes = measure(root.current!), now = JSON.stringify(panes);
            still = now === last ? still + 1 : 0;
            if (now !== last) {
                post(panes);
                if (glows) glows.style.clipPath = `path("${outside(panes, window.innerWidth, window.innerHeight)}")`;
            }
            last = now;
            frame = still < STILL ? requestAnimationFrame(step) : 0;
        };
        wake.current = () => { still = 0; frame ||= requestAnimationFrame(step); };
        const sizes = new ResizeObserver(() => wake.current());
        const watch = () => root.current?.querySelectorAll('.desk-card').forEach((el) => sizes.observe(el));
        const parts = new MutationObserver(() => { watch(); wake.current(); });
        parts.observe(root.current, { childList: true, subtree: true });
        watch();
        wake.current();
        return () => { cancelAnimationFrame(frame); sizes.disconnect(); parts.disconnect(); wake.current = () => {}; post([]); if (glows) glows.style.clipPath = ''; };
    }, [on, post]);
    useLayoutEffect(() => wake.current());
    return root;
}
