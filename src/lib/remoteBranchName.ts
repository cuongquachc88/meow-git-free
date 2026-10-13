/** Split a remote-tracking name like `origin/feature/x` into remote + branch. */
export function splitRemoteBranch(name: string): { remote: string; branch: string } | null {
  const i = name.indexOf("/");
  if (i <= 0 || i === name.length - 1) return null;
  return { remote: name.slice(0, i), branch: name.slice(i + 1) };
}
