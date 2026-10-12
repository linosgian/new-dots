export function hashColor(seed: string, palette: string[]): string {
  let hash = 0
  for (let i = 0; i < seed.length; i++) {
    hash = (hash * 31 + seed.charCodeAt(i)) >>> 0
  }
  return palette[hash % palette.length]
}

export const AVATAR_COLORS = [
  '#4a9e6b',
  '#5b8dd9',
  '#e07b39',
  '#8b5cf6',
  '#e85d75',
  '#0ea5a0',
  '#d4831d',
  '#6b7db3',
]

export const HOUSEHOLD_COLORS = [
  '#c2410c',
  '#0891b2',
  '#7c3aed',
  '#be123c',
  '#4d7c0f',
  '#a16207',
  '#1d4ed8',
  '#0f766e',
]
