import './token.ts';
import { StrictMode } from 'react';
import { createRoot } from 'react-dom/client';
// The order matters: the card's styles build on Sutragana's, and the last three files expect to come last.
import '@sutragana/index.css';
import './desk.css';
import 'katex/dist/katex.min.css';
import '@xyflow/react/dist/style.css';
import '@sutragana/Mobile.css';
import { AlertProvider } from '@sutragana/AlertProvider.tsx';
import { loadRest, loadUsed } from '@sutragana/heavy.ts';
import { Desk } from './Desk.tsx';

void loadUsed().then(() => {
    createRoot(document.getElementById('root')!).render(<StrictMode><AlertProvider><Desk /></AlertProvider></StrictMode>);
    setTimeout(loadRest, 2000);
});
