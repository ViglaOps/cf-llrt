import { Client } from "#api";
import { isId, resolveZoneId } from "../src/lib/resolve.ts";

export function resolveAccountIdSilent() {
  return process.env.CLOUDFLARE_ACCOUNT_ID;
}

export function getAccountId() {
  const id = resolveAccountIdSilent();
  if (!id) throw new Error("Set CLOUDFLARE_ACCOUNT_ID.");
  return id;
}

export function createCommandClient() {
  const token = process.env.CLOUDFLARE_API_TOKEN;
  if (!token) throw new Error("Set CLOUDFLARE_API_TOKEN.");
  return new Client({
    baseUrl: process.env.CLOUDFLARE_API_BASE_URL ?? "https://api.cloudflare.com/client/v4",
    headers: { authorization: "Bearer " + token },
  });
}

export function getZoneId({ zone }, client) {
  const value = zone ?? process.env.CLOUDFLARE_ZONE_ID;
  if (!value) throw new Error("Pass --zone or set CLOUDFLARE_ZONE_ID.");
  return isId(value) ? value : resolveZoneId(client, getAccountId(), value);
}

export function getWorkerName({ scriptName }) {
  if (!scriptName) throw new Error("Pass --worker <name>.");
  return scriptName;
}

export function promptForRequiredField(name) {
  throw new Error("Missing --" + name);
}
export { promptForRequiredField as promptForRequiredEnumField };

export function confirmDelete({ force, message }) {
  if (force === true) return true;
  throw new Error((message ?? "Confirmation required.") + " Pass --force to confirm.");
}

export function runWithTelemetry(_meta, _argv, run) {
  return run();
}

export function withProgress(_label, run) {
  return run();
}

export const LOCAL_ACCOUNT_ID = "local";
export const theme = { brand: (text) => text };
