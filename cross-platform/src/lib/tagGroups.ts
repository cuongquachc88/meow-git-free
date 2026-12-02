export interface TagGroup {
  /** Shared prefix; empty string for tags with no recognisable prefix. */
  prefix: string;
  tags: string[];
}

/** `release/1.0` → `release`, `build-42` → `build`, `v1.2.3` → `v`; `""` when none applies. */
export function tagPrefix(name: string): string {
  const slash = name.indexOf("/");
  if (slash > 0) return name.slice(0, slash);
  const sep = name.search(/[-_]/);
  if (sep > 0) return name.slice(0, sep);
  const m = /^([A-Za-z]+)\d/.exec(name);
  return m ? m[1] : "";
}

/**
 * Group tags by prefix. A prefix shared by only one tag is folded into the
 * ungrouped bucket so single tags are not hidden behind a header.
 */
export function groupTagsByPrefix(names: string[]): TagGroup[] {
  const byPrefix = new Map<string, string[]>();
  for (const name of names) {
    const p = tagPrefix(name);
    const list = byPrefix.get(p);
    if (list) list.push(name);
    else byPrefix.set(p, [name]);
  }

  const groups: TagGroup[] = [];
  const loose: string[] = [];
  for (const [prefix, tags] of byPrefix) {
    if (prefix && tags.length > 1) {
      groups.push({ prefix, tags: [...tags].sort() });
    } else {
      loose.push(...tags);
    }
  }
  groups.sort((a, b) => a.prefix.localeCompare(b.prefix));
  if (loose.length > 0) groups.push({ prefix: "", tags: loose.sort() });
  return groups;
}
