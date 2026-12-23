// Where the app draws Liquid Glass under the page (Glass.swift). The page leaves those parts empty (desk.css).
import { useEffect, useLayoutEffect, useRef } from 'react';

export type Pane = { id: string; role: 'sheet' | 'tile' | 'band'; x: number; y: number; w: number; h: number; radius: number; turn: number; tint?: string };
type Matrix = { a: number; b: number; c: number; d: number; e: number; f: number };

/** Where a point of an element lands once the element's transform turns it around its origin. */
export function placedAt(m: Matrix, origin: { x: number; y: number }, x: number, y: number): { x: number; y: number } {
    const dx = x - origin.x, dy = y - origin.y;
    return { x: m.a * dx + m.c * dy + m.e + origin.x, y: m.b * dx + m.d * dy + m.f + origin.y };
}

const HOSTS = '.desk-card, .desk-chip';
const PARTS: [string, Pane['role']][] = [['.desk-band', 'band'], ['.desk-sheet header', 'tile'], ['.desk-tile', 'tile'], ['.desk-compose', 'tile'], ['.desk-error', 'tile']];
const STILL = 20;  // Frames without a change before the loop rests. A transition starts a frame or two after its render.

/** The place of a part in its card before the card moves, whatever elements lie between the two. */
function within(part: HTMLElement, host: HTMLElement) {
    let x = 0, y = 0;
    for (let el: HTMLElement | null = part; el && el !== host; el = el.offsetParent as HTMLElement | null) { x += el.offsetLeft; y += el.offsetTop; }
    return { x, y };
}

function measure(root: HTMLElement): Pane[] {
    return [...root.querySelectorAll<HTMLElement>(HOSTS)].flatMap((host) => {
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
        if (host.matches('.desk-chip')) return [pane(host, 'tile', 'chip')];
        return [pane(host, 'sheet', 'sheet'), ...PARTS.flatMap(([css, role]) => [...host.querySelectorAll<HTMLElement>(css)].map((el, i) => pane(el, role, `${css}${i}`)))];
    });
}

/** Tells the app where the glass lies, on each frame while a card moves or a tile changes its size. */
export function useGlass(on: boolean, post: ((panes: Pane[]) => void) | undefined) {
    const root = useRef<HTMLDivElement>(null);
    const wake = useRef(() => {});
    useEffect(() => {
        if (!on || !post || !root.current) return;
        let frame = 0, still = 0, last = '';
        const step = () => {
            const panes = measure(root.current!), now = JSON.stringify(panes);
            still = now === last ? still + 1 : 0;
            if (now !== last) post(panes);
            last = now;
            frame = still < STILL ? requestAnimationFrame(step) : 0;
        };
        wake.current = () => { still = 0; frame ||= requestAnimationFrame(step); };
        const sizes = new ResizeObserver(() => wake.current());
        const watch = () => root.current?.querySelectorAll('.desk-card, .desk-tile, .desk-compose').forEach((el) => sizes.observe(el));
        const parts = new MutationObserver(() => { watch(); wake.current(); });
        parts.observe(root.current, { childList: true, subtree: true });
        watch();
        wake.current();
        return () => { cancelAnimationFrame(frame); sizes.disconnect(); parts.disconnect(); wake.current = () => {}; post([]); };
    }, [on, post]);
    useLayoutEffect(() => wake.current());
    return root;
}
