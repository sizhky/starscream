// Selected text on a card copies itself, and a rainbow runs around it for a moment.
import { useCallback, useEffect, useRef, useState, type RefObject } from 'react';
import { outline, type Box } from './desk.ts';

/** The text the user can select: the answer and the heading, but not the question form, whose fields have their own selection. */
const readable = (at: EventTarget | null) => {
    const el = at instanceof Element ? at : null;
    return el && !el.closest('.desk-form, button') ? el.closest<HTMLElement>('.desk-thread, .desk-sheet header > div') : null;
};

export type Marked = { boxes: Box[]; w: number; h: number; n: number };

/** Copies each selection as the mouse button comes up. `selecting` is true until then, because the pointer may leave the card. */
export function useCopyOnSelect(copy: (text: string) => void): { marked: Marked | null; unmark: () => void; selecting: RefObject<boolean> } {
    const [marked, setMarked] = useState<Marked | null>(null);
    const selecting = useRef(false), count = useRef(0);
    const unmark = useCallback(() => setMarked(null), []);
    useEffect(() => {
        let from: HTMLElement | null = null;
        const down = (e: PointerEvent) => { from = e.button ? null : readable(e.target); selecting.current = !!from; };
        const cancel = () => { from = null; selecting.current = false; };
        const up = () => {
            const start = from;
            cancel();
            // A click on selected text drops the selection only after this event.
            if (start) setTimeout(() => {
                const selection = window.getSelection(), text = selection?.toString() ?? '', card = start.closest('.desk-card');
                if (!selection?.rangeCount || selection.isCollapsed || !text.trim() || !card) return;
                copy(text);
                const at = card.getBoundingClientRect(), clip = start.getBoundingClientRect(), range = selection.getRangeAt(0);
                const walker = document.createTreeWalker(start, NodeFilter.SHOW_TEXT), rects: DOMRect[] = [];
                // The rects of the whole range also hold the boxes of paragraphs, which are wider than their text.
                for (let node = walker.nextNode(); node; node = walker.nextNode()) {
                    if (!range.intersectsNode(node) || !node.textContent?.trim() || node.parentElement?.closest('.desk-form, .katex-mathml')) continue;
                    const part = document.createRange();
                    part.selectNodeContents(node);
                    if (node === range.startContainer) part.setStart(node, range.startOffset);
                    if (node === range.endContainer) part.setEnd(node, range.endOffset);
                    rects.push(...part.getClientRects());
                }
                const seen = { x: clip.x + 3, y: clip.y + 3, w: clip.width - 6, h: clip.height - 6 };
                const boxes = outline(rects.map((r) => ({ x: r.x, y: r.y, w: r.width, h: r.height })), seen).map((b) => ({ ...b, x: b.x - at.x, y: b.y - at.y }));
                setMarked(boxes.length ? { boxes, w: at.width, h: at.height, n: ++count.current } : null);
            });
        };
        window.addEventListener('pointerdown', down);
        window.addEventListener('pointerup', up);
        window.addEventListener('pointercancel', cancel);
        window.addEventListener('scroll', unmark, true);  // The outline would stay behind.
        return () => {
            window.removeEventListener('pointerdown', down);
            window.removeEventListener('pointerup', up);
            window.removeEventListener('pointercancel', cancel);
            window.removeEventListener('scroll', unmark, true);
        };
    }, [copy, unmark]);
    return { marked, unmark, selecting };
}

const RAINBOW = ['#ff4d6d', '#ff9f1c', '#ffe14d', '#3ddc84', '#2ec4ff', '#8b5cff', '#ff4d6d'];

/** One outline around all lines: the mask keeps what lies outside every box and within 2 px of one. */
export function Copied({ marked: { boxes, w, h }, onEnd }: { marked: Marked; onEnd: () => void }) {
    const lines = boxes.map((b, i) => <rect key={i} x={b.x} y={b.y} width={b.w} height={b.h} rx={6} />);
    return <>
        <svg className="desk-copied" width={w} height={h} aria-hidden onAnimationEnd={(e) => { if (e.target === e.currentTarget) onEnd(); }}>
            <defs>
                <linearGradient id="desk-rainbow" gradientUnits="userSpaceOnUse" x1={0} y1={0} x2={96} y2={48} spreadMethod="repeat">
                    {RAINBOW.map((c, i) => <stop key={i} offset={i / (RAINBOW.length - 1)} stopColor={c} />)}
                </linearGradient>
                <mask id="desk-lines" maskUnits="userSpaceOnUse" x={0} y={0} width={w} height={h}>
                    <g fill="#fff" stroke="#fff" strokeWidth={4}>{lines}</g><g fill="#000">{lines}</g>
                </mask>
            </defs>
            <g mask="url(#desk-lines)"><rect className="desk-rainbow" x={-120} width={w + 120} height={h} fill="url(#desk-rainbow)" /></g>
        </svg>
        <span className="desk-said" role="status">Copied</span>
    </>;
}
