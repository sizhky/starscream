// Test cards of every kind, on the desk while the settings window is open (Settings.swift). They live only in the page: no action leaves it.
import { stamp, type DeskCard } from './desk.ts';

const LONG = `## Good News: the import is **twice as fast**

It now reads the file once. Select this sentence to test copying, or scroll on to test the headings.

### What changed

1. We read each row *once*, and keep it in memory.
2. We write in groups of 500, as \`rows.chunked(500)\` does.

- [x] Old imports still work
- [ ] The largest file is not tested

### The numbers

| File | Before | After |
|---|---|---|
| Small | 1.2 s | 0.6 s |
| Large | 48 s | 23 s |

### The code

\`\`\`python
def load(path: str) -> list[Row]:
    with open(path) as file:
        return [Row.parse(line) for line in file if line.strip() and not line.startswith("#")]
\`\`\`

### Why it works

> Each file was read once per column.

A file with $n$ rows and $c$ columns took $O(n \\cdot c)$ reads. It takes $O(n)$ now. See [the Python guide](https://docs.python.org/3/library/csv.html).

### What is left

The largest file has 2 million rows, and we have not tried it yet.`;

const QUESTIONS = JSON.stringify([
    { header: 'Storage', question: 'Where should the imported rows go?', multi: false, options: [
        { label: 'SQLite', description: 'One file, and no server to run.' }, { label: 'Postgres', description: 'Better when several people write at once.' }] },
]);

type Kind = Pick<DeskCard, 'tool' | 'title' | 'question' | 'answer' | 'model' | 'colour' | 'event' | 'can'> & Partial<DeskCard>;
// The first three show each state and three apps.
const KINDS: Record<string, Kind> = {
    finished: { tool: 'claude-code', title: 'Faster import', question: 'Make the import faster', model: 'opus', colour: '#9a244f', event: 'completed', can: ['open', 'reply'], answer: LONG },
    approval: { tool: 'codex', title: 'Clean the build', question: 'Clean the build folder and build again', model: 'sol', colour: '#2a6fdb', event: 'input_needed', can: ['open'], answer: '',
        ask: { id: 'sample-approval', name: 'Bash', text: 'Remove the old build, then build again\n\n```sh\nmake clean && make build\n```' } },
    failed: { tool: 'sutragana', title: 'Weekly report', question: 'Write the weekly report', model: 'luna', colour: '#6b4bd6', event: 'failed', can: ['open', 'reply'], project_id: 'starscream',
        answer: 'The model did not answer in time. Every action on this card fails too, so you can test that.' },
    question: { tool: 'sutragana', title: 'Import plan', question: 'Plan the import', model: 'astra', colour: '#1d2a5c', event: 'input_needed', can: ['open', 'reply'], project_id: 'starscream',
        answer: `Both choices work for the files we have. One question decides the rest.\n\n\`\`\`sutragana-questions\n${QUESTIONS}\n\`\`\`` },
    ask: { tool: 'claude-code', title: 'Release', question: 'Prepare the release', model: 'fable', colour: '#c25a1c', event: 'input_needed', can: ['open'], answer: '',
        ask: { id: 'sample-ask', questions: [
            { header: 'Checks', question: 'Which checks should run first?', multiSelect: true, options: [{ label: 'Tests', description: 'About a minute.' }, { label: 'Types' }, { label: 'Lint' }] },
            { header: 'Version', question: 'Which version is this?', options: [{ label: '1.4.0', description: 'New features.' }, { label: '1.3.1', description: 'Fixes only.' }] }] } },
    draft: { tool: 'codex-desktop', title: 'Rename the settings', model: 'sol', colour: '#2a6fdb', event: 'completed', can: ['open', 'draft'], answer: 'I renamed them in all 14 files.',
        question: 'Rename every setting that starts with "desk" so that it starts with "card", keep the old names working for one more release, and list each file that you changed so that I can check them one by one before we ship' },
    readonly: { tool: 'claude-desktop', title: 'Holiday dates', question: 'Which days are free in January?', model: 'haiku', colour: '#2f8f6b', event: 'completed', can: ['open'], read: true,
        answer: 'The 1st and the 26th. This card was read, and it takes no reply.' },
};

/** The test cards. `at` differs each time the window opens, so the cards that the user took off come back. The first card is the newest. */
export const samples = (at: string): DeskCard[] => Object.entries(KINDS).map(([kind, card], i) =>
    ({ project: 'Test cards', turn: '', at: `${at}.${9 - i}`, session: `sample-${kind}`, sample: true, ...card }));

/** What an action on a test card returns: nothing happens, and the failed card shows how a failed action looks. */
export const sampleAct = async (card: DeskCard) => card.event === 'failed' ? 'This test card fails on purpose.' : '';

/** The cards on the desk: every real one, and at most three test cards, because more of them leave no room for a question on a closed card.
 *  When the user takes a test card off, the next kind takes its place. */
export function onDesk(cards: DeskCard[], gone: string[], most = 3): DeskCard[] {
    let tests = 0;
    return cards.filter((c) => !gone.includes(stamp(c)) && (!c.sample || ++tests <= most));
}
