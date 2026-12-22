import {
  Home,
  History,
  Search,
  Library,
  Plus,
  Heart,
  Settings,
  Upload,
  X,
} from 'lucide-react';
import type { AppView, Playlist } from '../types';
import { Logo } from './Logo';

interface SidebarProps {
  view: AppView;
  playlists: Playlist[];
  likedCount: number;
  mobileOpen: boolean;
  onCloseMobile: () => void;
  onNavigate: (view: AppView) => void;
  onCreatePlaylist: () => void;
  onImportAudio: () => void;
}

export function Sidebar({
  view,
  playlists,
  likedCount,
  mobileOpen,
  onCloseMobile,
  onNavigate,
  onCreatePlaylist,
  onImportAudio,
}: SidebarProps) {
  const navItems: Array<{ kind: 'home' | 'search' | 'library' | 'history' | 'settings'; label: string; icon: typeof Home }> = [
    { kind: 'home', label: 'Home', icon: Home },
    { kind: 'search', label: 'Search', icon: Search },
    { kind: 'library', label: 'Your Library', icon: Library },
    { kind: 'history', label: 'History', icon: History },
    { kind: 'settings', label: 'Settings', icon: Settings },
  ];

  const handleNav = (next: AppView) => {
    onNavigate(next);
    onCloseMobile();
  };

  const inner = (
    <aside
      className="w-64 h-full flex flex-col shrink-0 select-none"
      style={{
        background: 'var(--rx-sidebar)',
        borderRight: '1px solid var(--rx-rim-soft)',
      }}
    >
      <div className="p-5 pb-4 flex items-center justify-between">
        <button
          onClick={() => handleNav({ kind: 'home' })}
          className="cursor-pointer focus:outline-none"
          aria-label="Go to REVOLVIX Home"
        >
          <Logo size={40} />
        </button>
        <button
          onClick={onCloseMobile}
          className="md:hidden p-1.5 rounded-lg hover:opacity-80 cursor-pointer"
          style={{ color: 'var(--rx-muted)' }}
          aria-label="Close navigation"
        >
          <X size={20} />
        </button>
      </div>

      <nav className="px-3 space-y-1">
        {navItems.map(({ kind, label, icon: Icon }) => {
          const active = view.kind === kind;
          return (
            <button
              key={kind}
              onClick={() =>
                handleNav(
                  kind === 'library' ? { kind, tab: 'playlists' } : kind === 'history' ? { kind, tab: 'listening' } : { kind }
                )
              }
              className="flex items-center gap-3.5 w-full text-left px-3 py-2.5 rounded-xl font-medium text-sm cursor-pointer transition-colors"
              style={{
                color: active ? 'var(--rx-text)' : 'var(--rx-muted)',
                background: active ? 'rgba(104, 220, 146, 0.14)' : 'transparent',
              }}
            >
              <Icon
                size={20}
                style={{ color: active ? 'var(--rx-accent)' : undefined }}
              />
              <span>{label}</span>
            </button>
          );
        })}
      </nav>

      <div
        className="mx-3 mt-4 pt-4 space-y-1.5"
        style={{ borderTop: '1px solid var(--rx-rim-soft)' }}
      >
        <button
          onClick={() => {
            onImportAudio();
            onCloseMobile();
          }}
          className="flex items-center gap-3 w-full px-3 py-2 rounded-xl text-sm font-medium cursor-pointer transition-colors hover:bg-white/5"
          style={{ color: 'var(--rx-text)' }}
        >
          <span
            className="w-7 h-7 rounded-lg flex items-center justify-center shrink-0"
            style={{
              background: 'rgba(104, 220, 146, 0.18)',
              color: 'var(--rx-accent)',
            }}
          >
            <Upload size={15} />
          </span>
          <span>Import Audio</span>
        </button>

        <button
          onClick={() => {
            onCreatePlaylist();
            onCloseMobile();
          }}
          className="flex items-center gap-3 w-full px-3 py-2 rounded-xl text-sm font-medium cursor-pointer transition-colors hover:bg-white/5"
          style={{ color: 'var(--rx-muted)' }}
        >
          <span
            className="w-7 h-7 rounded-lg flex items-center justify-center shrink-0"
            style={{
              background: 'var(--rx-card)',
              color: 'var(--rx-text)',
              border: '1px solid var(--rx-rim-soft)',
            }}
          >
            <Plus size={16} />
          </span>
          <span>Create Playlist</span>
        </button>

        <button
          onClick={() => handleNav({ kind: 'liked' })}
          className="flex items-center gap-3 w-full px-3 py-2 rounded-xl text-sm font-medium cursor-pointer transition-colors hover:bg-white/5"
          style={{
            color: view.kind === 'liked' ? 'var(--rx-text)' : 'var(--rx-muted)',
            background:
              view.kind === 'liked' ? 'rgba(104, 220, 146, 0.14)' : 'transparent',
          }}
        >
          <span
            className="w-7 h-7 rounded-lg flex items-center justify-center shrink-0"
            style={{
              background: 'linear-gradient(135deg, #19663a 0%, #68dc92 100%)',
              color: '#07140c',
            }}
          >
            <Heart size={14} fill="currentColor" />
          </span>
          <span className="flex-1 text-left truncate">Liked Songs</span>
          <span className="text-xs opacity-70">{likedCount}</span>
        </button>
      </div>

      <div
        className="flex-1 overflow-y-auto mx-3 mt-4 pt-3 pb-4 space-y-0.5"
        style={{ borderTop: '1px solid var(--rx-rim-soft)' }}
      >
        <div
          className="px-3 pb-1.5 text-[11px] font-semibold uppercase tracking-widest"
          style={{ color: 'var(--rx-muted)' }}
        >
          Playlists
        </div>
        {playlists.map((pl) => {
          const active = view.kind === 'playlist' && view.id === pl.id;
          return (
            <button
              key={pl.id}
              onClick={() => handleNav({ kind: 'playlist', id: pl.id })}
              className="w-full text-left px-3 py-2 rounded-lg text-sm truncate cursor-pointer transition-colors hover:bg-white/5"
              style={{
                color: active ? 'var(--rx-accent)' : 'var(--rx-muted)',
                fontWeight: active ? 600 : 400,
              }}
            >
              {pl.name}
            </button>
          );
        })}
      </div>
    </aside>
  );

  return (
    <>
      <div className="hidden md:block h-full">{inner}</div>
      {mobileOpen && (
        <div className="fixed inset-0 z-50 flex md:hidden">
          <div
            className="fixed inset-0 bg-black/65"
            onClick={onCloseMobile}
            aria-hidden="true"
          />
          <div className="relative z-10 h-full">{inner}</div>
        </div>
      )}
    </>
  );
}
