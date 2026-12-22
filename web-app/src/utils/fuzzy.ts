function normalize(text: string): string {
  return text
    .toLowerCase()
    .replace(/[^a-z0-9\s]/g, ' ')
    .replace(/\s+/g, ' ')
    .trim();
}

function levenshtein(a: string, b: string): number {
  if (a === b) return 0;
  if (!a.length) return b.length;
  if (!b.length) return a.length;
  const dp = Array.from({ length: b.length + 1 }, (_, i) => i);
  for (let i = 1; i <= a.length; i++) {
    let prev = i - 1;
    dp[0] = i;
    for (let j = 1; j <= b.length; j++) {
      const temp = dp[j];
      const cost = a[i - 1] === b[j - 1] ? 0 : 1;
      dp[j] = Math.min(dp[j] + 1, dp[j - 1] + 1, prev + cost);
      prev = temp;
    }
  }
  return dp[b.length];
}

export function scoreFuzzyMatch(
  query: string,
  title: string,
  artist: string,
  album: string,
  genre = ''
): number {
  const q = normalize(query);
  if (!q) return 1;
  const hay = normalize(`${title} ${artist} ${album} ${genre}`);
  if (!hay) return 0;
  if (hay.includes(q)) return 1.0 + (normalize(title).startsWith(q) ? 0.4 : 0.15);

  const qTokens = q.split(' ');
  const hTokens = hay.split(' ');
  let total = 0;
  for (const qt of qTokens) {
    let best = 0;
    for (const ht of hTokens) {
      if (ht.includes(qt) || qt.includes(ht)) {
        best = Math.max(best, 0.92);
        break;
      }
      const dist = levenshtein(qt, ht);
      const sim = 1 - dist / Math.max(qt.length, ht.length, 1);
      if (sim > best) best = sim;
    }
    total += best;
  }
  return total / qTokens.length;
}
