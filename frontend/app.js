import { target, supabaseUrl, supabasePublishableKey } from "./config.js";

const spring = target === "spring";
const button = document.querySelector("#load");
const status = document.querySelector("#status");
const messages = document.querySelector("#messages");
const form = document.querySelector("#message-form");
const input = document.querySelector("#message");
const source = document.querySelector("#source");

source.textContent = spring
  ? "브라우저 → Spring API"
  : "브라우저 → Supabase Data API";

async function loadRelease() {
  if (!spring) return;
  const release = document.querySelector("#release");
  try {
    const [hello, version] = await Promise.all([fetch("/api/hello"), fetch("/version")]);
    if (!hello.ok || !version.ok) throw new Error();
    const { message, dbLabel } = await hello.json();
    release.textContent = message + " · commit " + (await version.text());
    const database = document.querySelector("#db-label");
    if (dbLabel) {
      database.textContent = "DB: " + dbLabel;
      database.hidden = false;
    }
  } catch {
    release.textContent = "앱 버전을 확인할 수 없어요.";
  }
}

async function loadMessages() {
  messages.replaceChildren();
  if (!spring && (!supabaseUrl || !supabasePublishableKey.startsWith("sb_publishable_"))) {
    status.textContent = "Vercel의 Supabase 환경 변수를 확인하고 다시 배포해 주세요.";
    return;
  }
  button.disabled = true;
  try {
    const url = spring ? "/api/messages" : new URL("/rest/v1/infra_messages", supabaseUrl);
    if (!spring) url.search = "select=body&order=id.asc&limit=5";
    const response = await fetch(url, spring ? {} : { headers: { apikey: supabasePublishableKey } });
    if (spring && response.status === 404) {
      status.textContent = "앱이 실행 중이에요. PostgreSQL을 연결하면 메시지를 저장할 수 있어요.";
      return;
    }
    if (!response.ok) throw new Error("HTTP " + response.status);
    const rows = await response.json();
    for (const { body } of rows) {
      const item = document.createElement("li");
      item.textContent = body;
      messages.append(item);
    }
    if (spring) {
      source.textContent = "브라우저 → Spring API → PostgreSQL";
      form.hidden = false;
    }
    status.textContent = rows.length ? rows.length + "건 조회" : "저장된 메시지가 없어요.";
  } catch (error) {
    status.textContent = "조회 실패: " + error.message;
  } finally {
    button.disabled = false;
  }
}

button.addEventListener("click", loadMessages);
form.addEventListener("submit", async (event) => {
  event.preventDefault();
  const submit = form.querySelector("button");
  submit.disabled = true;
  try {
    const response = await fetch("/api/messages", {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify({ body: input.value }),
    });
    if (!response.ok) throw new Error("HTTP " + response.status);
    input.value = "";
    await loadMessages();
  } catch (error) {
    status.textContent = "저장 실패: " + error.message;
  } finally {
    submit.disabled = false;
  }
});

loadRelease();
