export function formatTime(seconds: number): string {
  if (!Number.isFinite(seconds) || seconds < 0) return '0:00';
  const total = Math.floor(seconds);
  const mins = Math.floor(total / 60);
  const secs = total % 60;
  return `${mins}:${secs.toString().padStart(2, '0')}`;
}

export function formatTotalDuration(seconds: number): string {
  const total = Math.max(0, Math.round(seconds));
  const hrs = Math.floor(total / 3600);
  const mins = Math.floor((total % 3600) / 60);
  const secs = total % 60;
  if (hrs > 0) return `${hrs} hr ${mins} min`;
  if (mins > 0) return `${mins} min ${secs} sec`;
  return `${secs} sec`;
}

export function greetingForHour(hour: number): string {
  if (hour < 12) return 'Good morning';
  if (hour < 18) return 'Good afternoon';
  return 'Good evening';
}

export function parseAudioFilename(name: string): { title: string; artist: string } {
  const cleaned = name.replace(/\.[^.]+$/, '').replace(/_/g, ' ').trim();
  const split = cleaned.split(/\s+-\s+/);
  if (split.length >= 2) {
    return {
      artist: split[0].trim() || 'Local Artist',
      title: split.slice(1).join(' - ').trim() || cleaned,
    };
  }
  return { title: cleaned || 'Untitled Track', artist: 'Local File' };
}
