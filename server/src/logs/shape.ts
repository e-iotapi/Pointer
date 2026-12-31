// What an error may tell us: its kind and where it happened, never the text a person typed or a mark.
// The app applies the same two functions before it sends; server/test/fixtures/log_shape.json holds both to one answer.

const MAX_MESSAGE = 512;
const MAX_FRAMES = 40;

const PLUGIN_CODE = /^(?:\[|FirebaseException )([\w-]{1,40}\/[\w-]{1,60})(?:\]|$)/;
const NAME = "'[\\w$:#.<>?, ]{1,200}'"; // a class or member, in quotes
/**
 * The only sentences kept, each written whole by the compiler, a browser or a parser. Masking the rest is not enough:
 * "Cannot use 'in' operator to search for 'a' in Alice" and intl's "Invalid Number: Alice" quote nothing.
 */
const KNOWN = new RegExp(
  "^(?:((?:TypeError|NoSuchMethodError|LateInitializationError|FormatException): ).*?)?(" +
    `type ${NAME} is not a subtype of type ${NAME}|method not found: ${NAME}|(?:Field|Local) ${NAME} has (?:not|already) been initialized|` +
    "Null check operator used on a null value|Cannot (?:read|set) properties of (?:null|undefined)|(?:null|undefined) is not an object|" +
    `is not a function|Failed to fetch|Load failed|NetworkError|Invalid (?:double|radix|date format)|SyntaxError)|^Instance of ${NAME}`,
);
const SDK: [string, string][] = [
  ["Bad state", "StateError"],
  ["Invalid argument", "ArgumentError"],
  ["Unsupported operation", "UnsupportedError"],
  ["Concurrent modification", "ConcurrentModificationError"],
  ["Stack Overflow", "StackOverflowError"],
];
const CLASS = /^(?:minified:\w+|\w*(?:Error|Exception))\b/;
const FRAME = /[\w.-]{1,60}\.(?:js|mjs|dart):\d{1,7}:\d{1,7}/g;

/** A known sentence, else the error's class, else `Unknown`. */
export function messageShape(raw: string): string {
  const line = raw.trim().split(/[\r\n]/)[0];
  const plugin = PLUGIN_CODE.exec(line);
  if (plugin) return `FirebaseException ${plugin[1]}`;
  const known = KNOWN.exec(line);
  if (known) return known[2] ? (known[1] ?? "") + known[2] : known[0];
  return (SDK.find(([text]) => line.startsWith(text))?.[1] ?? CLASS.exec(line)?.[0] ?? "Unknown").slice(0, MAX_MESSAGE);
}

/** The code positions of a stack, `file:line:column` a line. The rest of a stack holds the message and page addresses. */
export const stackFrames = (raw: string): string => (raw.match(FRAME) ?? []).slice(0, MAX_FRAMES).join("\n");
