import { useLayoutEffect } from 'react';
import { Globe, Laptop, Pause, Play, SkipBack, SkipForward, Smartphone, X } from 'lucide-react';
import type { RemotePlaybackDevice } from '../types';
import type { Command } from '../utils/devices';
import { useEntrance } from '../utils/motion';

interface Controls {
  devices: RemotePlaybackDevice[];
  send: (device: RemotePlaybackDevice, command: Command) => Promise<void>;
}

export function RemotePlayers({ devices, send }: Controls) {
  return devices.map(d => {
    const Icon = d.platform === 'android' ? Smartphone : d.platform === 'web' ? Globe : Laptop;
    const action = d.playing ? 'pause' : 'play';
    return <div key={d.id} className="rounded-2xl px-4 py-3 space-y-2 bg-[var(--rx-elevated)]">
      <div className="flex items-center gap-2 text-sm font-semibold">
        <Icon size={16} /><span className="truncate">{d.label} · {d.id.slice(0, 4)}</span>
        <span className="ml-auto text-xs text-[var(--rx-accent)]">{d.pending ? 'Waiting…' : d.playing ? 'Playing' : 'Paused'}</span>
      </div>
      <div className="flex items-center gap-2">
        <div className="min-w-0 flex-1 text-sm">
          <div className="truncate">{d.title}</div>
          <div className="truncate text-xs text-[var(--rx-muted)]">{d.artist}</div>
        </div>
        {(['previous', action, 'next'] as const).map(cmd => {
          const ButtonIcon = cmd === 'previous' ? SkipBack : cmd === 'next' ? SkipForward : d.playing ? Pause : Play;
          return <button key={cmd} aria-label={cmd + ' on ' + d.label}
            disabled={d.pending || (cmd === 'next' && !d.next)} onClick={() => void send(d, cmd)}
            className="p-2 rounded-full cursor-pointer hover:bg-white/10 disabled:opacity-30 disabled:cursor-default">
            <ButtonIcon size={17} fill="currentColor" />
          </button>;
        })}
      </div>
    </div>;
  });
}

export function DeviceDialog({ devices, send, message, signedIn, close, account, reduced }: Controls & {
  message: string; signedIn: boolean; close: () => void; account: () => void; reduced: boolean;
}) {
  const dialog = useEntrance<HTMLDialogElement>('devices', reduced, 0, 18);
  useLayoutEffect(() => {
    const el = dialog.current!;
    el.showModal();
    return () => el.close();
  }, [dialog]);
  return <dialog ref={dialog} aria-labelledby="devices-title" onCancel={close}
    onClick={e => { if (e.target === dialog.current) close(); }}
    className="m-auto w-[min(420px,94vw)] max-h-[80dvh] rounded-3xl bg-[var(--rx-canvas)] text-[var(--rx-text)] backdrop:bg-black/60">
    <div className="p-5 space-y-4">
      <div className="flex items-center justify-between">
        <h2 id="devices-title" className="text-lg font-bold">Connect to a device</h2>
        <button onClick={close} aria-label="Close devices" className="p-2 cursor-pointer"><X size={18} /></button>
      </div>
      {signedIn && <RemotePlayers devices={devices} send={send} />}
      <p role="status" className="text-sm text-[var(--rx-muted)]">{signedIn ? message :
        'Sign in to control playback on your other computers and phones.'}</p>
      <button onClick={account} className="text-sm font-semibold cursor-pointer text-[var(--rx-accent)]">
        {signedIn ? 'Manage devices' : 'Sign in'}
      </button>
    </div>
  </dialog>;
}
