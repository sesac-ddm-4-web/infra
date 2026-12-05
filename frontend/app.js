import { supabaseUrl, supabasePublishableKey } from "./config.js";

const button = document.querySelector("#load");
const status = document.querySelector("#status");
const messages = document.querySelector("#messages");

button.addEventListener("click", async () => {
  messages.replaceChildren();
  if (!supabaseUrl || !supabasePublishableKey.startsWith("sb_publishable_")) {
    status.textContent = "config.js에 프로젝트 URL과 sb_publishable_ 키를 설정해 주세요.";
    return;
  }

  button.disabled = true;
  status.textContent = "불러오는 중…";
  try {
    const url = new URL("/rest/v1/infra_messages", supabaseUrl);
    url.search = "select=body&order=id.asc&limit=5";
    const response = await fetch(url, { headers: { apikey: supabasePublishableKey } });
    if (!response.ok) throw new Error(`HTTP ${response.status}`);

    const rows = await response.json();
    for (const { body } of rows) {
      const item = document.createElement("li");
      item.textContent = body;
      messages.append(item);
    }
    status.textContent = rows.length ? `${rows.length}건 · Network에서 요청 URL을 확인해 보세요.`
                                     : "응답은 성공했지만 조회된 메시지가 없어요.";
  } catch (error) {
    status.textContent = `요청 실패: ${error.message}. URL, 공개 키, 테이블 권한을 확인해 주세요.`;
  } finally {
    button.disabled = false;
  }
});
