import { copyFile, mkdir, writeFile } from "node:fs/promises";

const rawUrl = process.env.SUPABASE_URL?.trim();
const projectUrl = URL.canParse(rawUrl ?? "") ? new URL(rawUrl) : null;
const publishableKey = process.env.SUPABASE_PUBLISHABLE_KEY?.trim() ?? "";

if (
  !projectUrl ||
  projectUrl.protocol !== "https:" ||
  (rawUrl !== projectUrl.origin && rawUrl !== `${projectUrl.origin}/`)
) {
  console.error("Vercel 환경 변수 SUPABASE_URL에 https://로 시작하는 프로젝트 URL만 입력하세요.");
  process.exit(1);
}

if (!/^sb_publishable_[A-Za-z0-9_-]+$/.test(publishableKey)) {
  console.error("Vercel 환경 변수 SUPABASE_PUBLISHABLE_KEY에 sb_publishable_ 키만 입력하세요.");
  process.exit(1);
}

const source = new URL("../../frontend/", import.meta.url);
const output = new URL("../../dist/", import.meta.url);
await mkdir(output, { recursive: true });
for (const filename of ["index.html", "style.css", "app.js"]) {
  await copyFile(new URL(filename, source), new URL(filename, output));
}

await writeFile(
  new URL("config.js", output),
  [
    'export const target = "supabase";',
    `export const supabaseUrl = ${JSON.stringify(projectUrl.origin)};`,
    `export const supabasePublishableKey = ${JSON.stringify(publishableKey)};`,
    "",
  ].join("\n"),
);
