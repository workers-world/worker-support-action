#!/usr/bin/env node
/**
 * Fleet bot PR 类型目录：匹配 title/head，读取 autoMerge。
 * CLI:
 *   node fleet/catalog.mjs match --title T [--head H]
 *   node fleet/catalog.mjs auto-merge --id npm-deps
 *   node fleet/catalog.mjs type-label --id npm-deps
 *   node fleet/catalog.mjs ids
 */
import { readFileSync } from "node:fs";
import { dirname, join } from "node:path";
import { fileURLToPath } from "node:url";

const HERE = dirname(fileURLToPath(import.meta.url));
export const DEFAULT_CATALOG_PATH = join(HERE, "auto-merge.catalog.json");

/**
 * @typedef {{ id: string, autoMerge: boolean, title?: string, titlePrefix?: string, headPrefix?: string }} FleetType
 * @typedef {{ org?: string, method?: string, readyLabel?: string, types: FleetType[] }} FleetCatalog
 */

/** @param {string} [path] @returns {FleetCatalog} */
export function loadCatalog(path = process.env.FLEET_CATALOG_PATH || DEFAULT_CATALOG_PATH) {
  const raw = JSON.parse(readFileSync(path, "utf8"));
  if (!raw || !Array.isArray(raw.types)) {
    throw new Error(`invalid fleet catalog: ${path}`);
  }
  return raw;
}

/**
 * @param {FleetType} type
 * @param {string} title PR title
 * @param {string} [head] PR head branch
 */
export function typeMatches(type, title, head = "") {
  const t = String(title || "");
  const h = String(head);
  let titleOk = false;
  if (type.title) titleOk = t === type.title;
  else if (type.titlePrefix) titleOk = t.startsWith(type.titlePrefix);
  else titleOk = true;
  if (!titleOk) return false;
  if (type.headPrefix && h && !h.startsWith(type.headPrefix) && h !== type.headPrefix) {
    return false;
  }
  return true;
}

/**
 * @param {FleetCatalog} catalog
 * @param {{ title?: string, head?: string, labels?: string[] }} pr
 * @returns {FleetType | null}
 */
export function matchFleetType(catalog, pr) {
  const labels = pr.labels || [];
  for (const type of catalog.types) {
    if (labels.includes(`fleet:${type.id}`)) return type;
  }
  for (const type of catalog.types) {
    if (typeMatches(type, pr.title || "", pr.head || "")) return type;
  }
  return null;
}

/**
 * @param {FleetCatalog} catalog
 * @param {string} id fleet type id
 */
export function findType(catalog, id) {
  return catalog.types.find((t) => t.id === id) || null;
}

export function typeLabel(id) {
  return `fleet:${id}`;
}

function argOf(args, name) {
  const i = args.indexOf(name);
  if (i < 0) return "";
  return args[i + 1] || "";
}

function main(argv) {
  const cmd = argv[0];
  const catalog = loadCatalog();
  if (cmd === "match") {
    const hit = matchFleetType(catalog, {
      title: argOf(argv, "--title"),
      head: argOf(argv, "--head"),
    });
    if (hit) process.stdout.write(`${hit.id}\n`);
    return;
  }
  if (cmd === "auto-merge") {
    const type = findType(catalog, argOf(argv, "--id"));
    process.stdout.write(`${type?.autoMerge === true ? "true" : "false"}\n`);
    return;
  }
  if (cmd === "type-label") {
    process.stdout.write(`${typeLabel(argOf(argv, "--id"))}\n`);
    return;
  }
  if (cmd === "ids") {
    for (const t of catalog.types) process.stdout.write(`${t.id}\n`);
    return;
  }
  if (cmd === "ready-label") {
    process.stdout.write(`${catalog.readyLabel || "fleet:ready"}\n`);
    return;
  }
  process.stderr.write("usage: catalog.mjs match|auto-merge|type-label|ids|ready-label\n");
  process.exit(1);
}

const isDirect = process.argv[1] && fileURLToPath(import.meta.url) === process.argv[1];
if (isDirect) main(process.argv.slice(2));
