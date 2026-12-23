// The desk answers only its own pages. The app hands this page a secret (Panels.swift), and every request to the desk carries it.
// main.tsx imports this file first, because Sutragana's native.ts asks something while it loads.
const holder = window as unknown as { starscreamToken?: string };
const token = holder.starscreamToken ?? '';
delete holder.starscreamToken;

const plain = window.fetch.bind(window);
window.fetch = (input, init) => {
    const url = new URL(input instanceof Request ? input.url : input, window.location.href);
    if (url.origin !== window.location.origin) return plain(input, init);
    const headers = new Headers(init?.headers ?? (input instanceof Request ? input.headers : undefined));
    headers.set('X-Starscream-Token', token);
    return plain(input, { ...init, headers });
};

export {};
