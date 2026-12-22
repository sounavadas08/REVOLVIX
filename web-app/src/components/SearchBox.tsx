import { useState, type RefObject } from 'react';
import { Search, X } from 'lucide-react';

interface Props {
  inputRef: RefObject<HTMLInputElement>;
  query: string;
  suggestions: { value: string; label: string }[];
  onChange: (text: string) => void;
  onCommit: (text: string) => void;
}

export function SearchBox({ inputRef, query, suggestions, onChange, onCommit }: Props) {
  const [open, setOpen] = useState(false);
  const [selected, setSelected] = useState('');
  const expanded = open && suggestions.length > 0;
  const index = expanded ? suggestions.findIndex(s => s.value === selected) : -1;

  function close() {
    setOpen(false);
    setSelected('');
  }
  function submit(value: string) {
    close();
    if (!value.trim()) return;
    onChange(value.trim());
    onCommit(value.trim());
  }

  return (
    <div className="relative flex-1 min-w-0">
      <Search size={16} className="absolute left-3.5 top-1/2 -translate-y-1/2 pointer-events-none"
        style={{ color: 'var(--rx-muted)' }} />
      <input ref={inputRef} autoFocus autoComplete="off" spellCheck={false}
        role="combobox" aria-autocomplete="list" aria-label="Search music"
        aria-expanded={expanded} aria-controls={expanded ? 'search-choices' : undefined}
        aria-activedescendant={index >= 0 ? 'choice-' + index : undefined}
        value={query} placeholder="Songs, artists, albums…"
        onFocus={() => setOpen(true)} onBlur={close}
        onChange={e => { setSelected(''); setOpen(true); onChange(e.target.value); }}
        onKeyDown={e => {
          if (e.nativeEvent.isComposing) return;
          if (e.key === 'Escape') {
            e.stopPropagation();
            close();
          } else if (e.key === 'Enter') {
            e.preventDefault();
            submit(suggestions[index]?.value ?? query);
          } else if (suggestions.length && (e.key === 'ArrowDown' || e.key === 'ArrowUp')) {
            e.preventDefault();
            const n = suggestions.length;
            const next = e.key === 'ArrowDown' ? (index + 1) % n : (index <= 0 ? n - 1 : index - 1);
            setOpen(true);
            setSelected(suggestions[next].value);
            document.getElementById('choice-' + next)?.scrollIntoView({ block: 'nearest' });
          }
        }}
        className="w-full pl-10 pr-9 py-2 rounded-full text-sm outline-none focus:ring-1 focus:ring-[var(--rx-accent)]"
        style={{ background: 'var(--rx-card)', border: '1px solid var(--rx-rim)', color: 'var(--rx-text)' }}
      />
      {query && <button aria-label="Clear search"
        onClick={() => { onChange(''); inputRef.current?.focus(); }}
        className="absolute right-2.5 top-1/2 -translate-y-1/2 p-1 rounded-full hover:bg-white/10 cursor-pointer"
        style={{ color: 'var(--rx-muted)' }}><X size={14} /></button>}
      {expanded && (
        <ul role="listbox" id="search-choices" aria-label="Suggestions"
          className="absolute mt-2 -left-12 sm:left-0 w-[calc(100vw-2rem)] sm:w-full rounded-2xl p-1.5 max-h-[42dvh] overflow-y-auto shadow-xl"
          style={{ background: 'var(--rx-elevated)', border: '1px solid var(--rx-rim)' }}>
          {suggestions.map(({ value, label }, i) => (
            <li key={value} id={'choice-' + i} role="option" aria-selected={index === i}
              onMouseDown={e => e.preventDefault()} onClick={() => submit(value)}
              className="flex items-center gap-2 rounded-xl px-3 py-2.5 cursor-pointer text-sm hover:bg-[var(--rx-card-hover)] aria-selected:bg-[var(--rx-card-hover)]">
              <Search size={14} className="shrink-0" style={{ color: 'var(--rx-muted)' }} />
              <span className="flex-1 truncate">{value}</span>
              <span className="text-xs" style={{ color: 'var(--rx-muted)' }}>{label}</span>
            </li>
          ))}
        </ul>
      )}
    </div>
  );
}
