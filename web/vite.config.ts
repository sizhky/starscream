import { fileURLToPath } from 'node:url';
import react from '@vitejs/plugin-react';
import { defineConfig } from 'vite';

// The Makefile links node_modules and sutragana to the frontend of a Sutragana checkout. The built page needs neither.
const here = (path: string) => fileURLToPath(new URL(path, import.meta.url));

export default defineConfig({
    root: here('.'),
    plugins: [react()],
    resolve: { alias: { '@sutragana': here('./sutragana') }, dedupe: ['react', 'react-dom'] },
    define: { __BUILD_TIME__: JSON.stringify('') },
    build: { outDir: here('../build/web'), emptyOutDir: true, chunkSizeWarningLimit: 4000 },
});
