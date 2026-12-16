export function resolveCurrentUser(api = null) {
  return (
    api?.getCurrentUser?.() ||
    api?.container?.lookup?.("service:current-user") ||
    null
  );
}

export function currentUsernameLower(api = null) {
  const user = resolveCurrentUser(api);
  const value = user?.username || "";
  return String(value).trim().toLowerCase();
}
