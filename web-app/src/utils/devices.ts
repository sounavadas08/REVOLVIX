import type { RemotePlaybackDevice } from '../types';

export type Command = 'play' | 'pause' | 'previous' | 'next';
type Request = (action: 'list' | 'send', data: Record<string, unknown>) =>
  Promise<{ devices?: RemotePlaybackDevice[]; accepted?: boolean }>;

export class DeviceList {
  devices: RemotePlaybackDevice[] = [];
  message = 'Looking for devices…';
  private revision = 0;
  private sending = false;
  private request: Request;
  private local: string;
  private update: () => void;

  constructor(local: string, request: Request, update: () => void) {
    this.local = local;
    this.request = request;
    this.update = update;
  }

  async refresh() {
    if (this.sending) return;
    const revision = ++this.revision;
    try {
      const { devices } = await this.request('list', {});
      if (revision !== this.revision) return;
      this.devices = (devices ?? []).filter(d => d.id !== this.local);
      this.message = this.devices.length ? '' : 'Play a song on another device signed in to this account.';
    } catch {
      if (revision !== this.revision) return;
      this.devices = [];
      this.message = 'Can’t reach your devices. Retrying…';
    }
    this.update();
  }

  async send(target: RemotePlaybackDevice, command: Command) {
    const device = this.devices.find(d => d.id === target.id && d.instance === target.instance);
    if (!device || this.sending || device.pending || (command === 'next' && !device.next)) return;
    this.sending = true;
    ++this.revision;
    this.devices = this.devices.map(d => d === device ? { ...d, pending: true } : d);
    this.message = '';
    this.update();
    try {
      const result = await this.request('send', { target: device.id, instance: device.instance, command });
      if (!result.accepted) this.message = 'Device busy or track changed. Refreshing…';
    } catch {
      this.message = 'Couldn’t confirm the command. Checking playback…';
    } finally {
      this.sending = false;
      this.update();
    }
  }
}

export function playbackAction(command: string | undefined, playing: boolean, next: boolean) {
  if ((command === 'play' && !playing) || (command === 'pause' && playing)) return 'toggle';
  if (command === 'previous' || (command === 'next' && next)) return command;
}
