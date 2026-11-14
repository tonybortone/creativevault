// ULID: 48 bit time plus 80 bit randomness, Crockford base 32, 26 characters.
// https://github.com/ulid/spec

const ALPHABET = '0123456789ABCDEFGHJKMNPQRSTVWXYZ';
const TIME_LENGTH = 10;
const RANDOM_LENGTH = 16;
const MAX_TIME = 2 ** 48 - 1;

export type RandomBytes = (length: number) => Uint8Array;

const defaultRandom: RandomBytes = (length) => {
  const bytes = new Uint8Array(length);
  globalThis.crypto.getRandomValues(bytes);
  return bytes;
};

export function encodeTime(time: number): string {
  if (!Number.isInteger(time) || time < 0 || time > MAX_TIME) {
    throw new RangeError(`ULID time out of range: ${time}`);
  }
  let out = '';
  let rest = time;
  for (let i = 0; i < TIME_LENGTH; i++) {
    const mod = rest % 32;
    out = ALPHABET[mod] + out;
    rest = (rest - mod) / 32;
  }
  return out;
}

export function encodeRandom(random: RandomBytes = defaultRandom): string {
  // 16 characters of 5 bits each. One byte per character keeps it simple
  // and unbiased because 256 is a multiple of 32.
  const bytes = random(RANDOM_LENGTH);
  let out = '';
  for (let i = 0; i < RANDOM_LENGTH; i++) out += ALPHABET[bytes[i]! % 32];
  return out;
}

export function ulid(time: number = Date.now(), random: RandomBytes = defaultRandom): string {
  return encodeTime(time) + encodeRandom(random);
}

export function decodeTime(id: string): number {
  if (!isUlid(id)) throw new TypeError(`Not a ULID: ${id}`);
  let time = 0;
  for (const char of id.slice(0, TIME_LENGTH)) time = time * 32 + ALPHABET.indexOf(char);
  return time;
}

export function isUlid(value: string): boolean {
  return /^[0-7][0-9A-HJKMNP-TV-Z]{25}$/.test(value);
}
