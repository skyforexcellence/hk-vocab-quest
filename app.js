const $ = (selector) => document.querySelector(selector);
const $$ = (selector) => [...document.querySelectorAll(selector)];

const LEVEL_ACCENTS = ["#48d6a0", "#71c5fa", "#7da8ff", "#c1a2ff", "#f4c15d"];
const MODE_NAMES = { mixed: "混合挑戰", meaning: "詞義選擇", cloze: "例句填空", spelling: "拼字挑戰" };
const LEVEL_NAMES = { 1: "初中基礎", 2: "初中進階", 3: "中學核心", 4: "高中進階", 5: "DSE 挑戰" };
const SAVE_KEY = "vocabQuestResponsiveProgress.v1";
const ROUND_LENGTH = 10;

let dataset;
let words = [];
let state;
let round = null;
let currentQuestion = null;
let activeDictionaryFilter = "all";
let dictionaryLimit = 30;
let pauseOverlay = null;
let hintPenalty = 0;

function defaultState() {
  return { selectedLevel: 1, selectedMode: "mixed", mastered: [], wrong: [], totalScore: 0, roundsCompleted: 0, bestRoundScore: 0 };
}

function loadState() {
  try {
    const saved = JSON.parse(localStorage.getItem(SAVE_KEY) || "null");
    if (!saved || saved.version !== 1) return defaultState();
    const validIds = new Set(words.map((word) => word.id));
    return {
      ...defaultState(),
      selectedLevel: Math.min(5, Math.max(1, Number(saved.selectedLevel) || 1)),
      selectedMode: Object.hasOwn(MODE_NAMES, saved.selectedMode) ? saved.selectedMode : "mixed",
      mastered: [...new Set((saved.mastered || []).map(Number).filter((id) => validIds.has(id)))],
      wrong: [...new Set((saved.wrong || []).map(Number).filter((id) => validIds.has(id)))],
      totalScore: Math.max(0, Number(saved.totalScore) || 0),
      roundsCompleted: Math.max(0, Number(saved.roundsCompleted) || 0),
      bestRoundScore: Math.max(0, Number(saved.bestRoundScore) || 0),
    };
  } catch {
    return defaultState();
  }
}

function saveState() {
  try {
    localStorage.setItem(SAVE_KEY, JSON.stringify({ version: 1, ...state }));
  } catch {
    // Keep the game playable if the browser blocks local storage.
  }
}

function shuffle(items) {
  const copy = [...items];
  for (let index = copy.length - 1; index > 0; index -= 1) {
    const other = Math.floor(Math.random() * (index + 1));
    [copy[index], copy[other]] = [copy[other], copy[index]];
  }
  return copy;
}

function sampleDistractors(target, pool, count = 3) {
  const candidates = pool.filter((word) => word.id !== target.id && word.word !== target.word && word.zh !== target.zh);
  const samePos = shuffle(candidates.filter((word) => word.pos === target.pos));
  const otherPos = shuffle(candidates.filter((word) => word.pos !== target.pos));
  const picked = [];
  const seen = new Set([target.zh]);
  for (const word of [...samePos, ...otherPos]) {
    if (picked.length >= count) break;
    if (seen.has(word.zh)) continue;
    seen.add(word.zh);
    picked.push(word);
  }
  return picked;
}

function makeQuestion(word, type, levelPool) {
  const question = { ...word, type, cloze: word.example.replace(new RegExp(`\\b${escapeRegExp(word.word)}\\b`, "i"), "________") };
  if (type === "meaning" || type === "cloze") {
    const options = [word, ...sampleDistractors(word, levelPool)].map((entry) => ({
      label: type === "meaning" ? entry.zh : entry.word,
      sublabel: type === "cloze" ? entry.pos : "",
      wordId: entry.id,
      correct: entry.id === word.id,
    }));
    question.options = shuffle(options);
  }
  if (type === "spelling") {
    const letters = [...word.word.toLowerCase()];
    const decoys = "eariotnslcudpmhgbfywkvxz";
    const extras = Math.min(4, Math.max(2, 14 - letters.length));
    for (let index = 0; index < extras; index += 1) letters.push(decoys[Math.floor(Math.random() * decoys.length)]);
    question.letterBank = shuffle(letters);
  }
  return question;
}

function escapeRegExp(text) {
  return text.replace(/[.*+?^${}()|[\]\\]/g, "\\$&");
}

function setView(id) {
  $$('.view').forEach((view) => { view.hidden = view.id !== id; });
  window.scrollTo({ top: 0, behavior: "smooth" });
  closePause();
}

function masteryCount(level = null) {
  const mastered = new Set(state.mastered);
  return words.filter((word) => mastered.has(word.id) && (level === null || word.level === level)).length;
}

function renderHome() {
  const levels = dataset.levels;
  const list = $("#level-list");
  list.replaceChildren();
  for (const level of levels) {
    const button = document.createElement("button");
    button.type = "button";
    button.className = "level-card";
    button.setAttribute("aria-pressed", String(level.id === state.selectedLevel));
    button.style.setProperty("--level-accent", LEVEL_ACCENTS[level.id - 1]);
    button.innerHTML = `<span class="level-index">LV ${level.id}</span><span class="level-name"></span><span class="level-progress"></span>`;
    button.querySelector(".level-name").textContent = level.name;
    button.querySelector(".level-progress").textContent = `${masteryCount(level.id)} / ${level.count} 已掌握`;
    button.addEventListener("click", () => {
      state.selectedLevel = level.id;
      saveState();
      renderHome();
    });
    list.append(button);
  }
  const mastered = masteryCount();
  $("#mastery-count").textContent = `${mastered.toLocaleString()} / ${words.length.toLocaleString()}`;
  $(".mastery-card .progress-track").setAttribute("aria-valuenow", String(mastered));
  $("#mastery-bar").style.width = `${words.length ? (mastered / words.length) * 100 : 0}%`;
  $("#mastery-note").textContent = state.roundsCompleted
    ? `已完成 ${state.roundsCompleted} 局 · 累積 ${state.totalScore.toLocaleString()} 分 · 錯詞 ${state.wrong.length} 個`
    : "完成練習後，你的學習進度會保存在此裝置。";
  $("#mode-select").value = state.selectedMode;
}

function startRound(level = state.selectedLevel, mode = state.selectedMode, reviewOnly = false) {
  const mastered = new Set(state.mastered);
  const pool = reviewOnly
    ? words.filter((word) => state.wrong.includes(word.id))
    : shuffle(words.filter((word) => word.level === level && !mastered.has(word.id))).concat(shuffle(words.filter((word) => word.level === level && mastered.has(word.id))));
  if (!pool.length) {
    if (reviewOnly) renderReview();
    else window.alert("這個級別暫時沒有可練習的詞彙。請試試其他級別。");
    return;
  }
  const chosen = shuffle(pool).slice(0, Math.min(ROUND_LENGTH, pool.length));
  const cycle = ["meaning", "cloze", "spelling"];
  const questions = chosen.map((word, index) => makeQuestion(word, mode === "mixed" ? cycle[index % cycle.length] : mode, words.filter((entry) => entry.level === word.level)));
  round = { level, mode, reviewOnly, questions, index: 0, score: 0, correct: 0, wrong: 0, combo: 0, maxCombo: 0, records: [], hintCount: 0, points: 0, startedAt: Date.now() };
  state.selectedLevel = level || state.selectedLevel;
  state.selectedMode = mode;
  saveState();
  setView("quiz-view");
  renderQuestion();
}

function renderQuestion() {
  if (!round || round.index >= round.questions.length) return finishRound();
  currentQuestion = round.questions[round.index];
  const q = currentQuestion;
  $("#quiz-level").textContent = round.reviewOnly ? "錯詞重溫" : `Lv ${q.level} · ${LEVEL_NAMES[q.level]}`;
  $("#quiz-counter").textContent = `${round.index + 1} / ${round.questions.length}`;
  $("#quiz-score").textContent = `${round.score} 分`;
  $("#round-progress").style.width = `${(round.index / round.questions.length) * 100}%`;
  $("#question-mode").textContent = MODE_NAMES[q.type];
  $("#answer-feedback").hidden = true;
  $("#answer-feedback").className = "feedback";
  $("#next-question").hidden = true;
  $("#answer-options").hidden = q.type === "spelling";
  $("#answer-options").replaceChildren();
  $("#spelling-area").hidden = q.type !== "spelling";

  if (q.type === "meaning") {
    $("#quiz-question").textContent = q.word;
    $("#quiz-hint").textContent = `(${q.pos})　選出最合適的繁體中文解釋`;
    renderOptions(q.options);
  } else if (q.type === "cloze") {
    $("#quiz-question").textContent = q.cloze;
    $("#quiz-hint").textContent = `(${q.pos})　${q.zh}　選出適合填入句子的單字`;
    renderOptions(q.options);
  } else {
    $("#quiz-question").textContent = q.zh;
    $("#quiz-hint").textContent = `${q.pos} · 拼出單字（${q.word.length} 個字母）`;
    renderSpelling();
  }
}

function renderOptions(options) {
  const host = $("#answer-options");
  options.forEach((option, index) => {
    const button = document.createElement("button");
    button.type = "button";
    button.className = "answer-option";
    button.dataset.optionIndex = String(index);
    button.innerHTML = `<span class="option-label"></span><span class="option-pos"></span>`;
    button.querySelector(".option-label").textContent = `${String.fromCharCode(65 + index)}.　${option.label}`;
    button.querySelector(".option-pos").textContent = option.sublabel ? ` (${option.sublabel})` : "";
    button.addEventListener("click", () => submitAnswer(option.correct, button));
    host.append(button);
  });
}

function renderSpelling() {
  const host = $("#spelling-area");
  host.replaceChildren();
  round.spellSelections = [];
  const slots = document.createElement("div");
  slots.className = "spelling-slots";
  slots.setAttribute("aria-label", "已選字母");
  const bank = document.createElement("div");
  bank.className = "letter-bank";
  const actions = document.createElement("div");
  actions.className = "spelling-actions";
  const hint = makeButton("提示 −30 分", "button button-secondary");
  const erase = makeButton("⌫ 刪除", "button button-quiet");
  const clear = makeButton("清除", "button button-quiet");
  const submit = makeButton("提交答案", "button button-primary");
  hint.addEventListener("click", useHint);
  erase.addEventListener("click", () => { round.spellSelections.pop(); updateSpellingSlots(); });
  clear.addEventListener("click", () => { round.spellSelections = []; round.hintCount = 0; updateSpellingSlots(); });
  submit.addEventListener("click", () => submitAnswer(round.spellSelections.map((index) => currentQuestion.letterBank[index]).join("").toLowerCase() === currentQuestion.word.toLowerCase()));
  actions.append(hint, erase, clear, submit);
  host.append(slots, bank, actions);
  currentQuestion.letterBank.forEach((letter, index) => {
    const tile = makeButton(letter.toUpperCase(), "letter-tile");
    tile.setAttribute("aria-label", `字母 ${letter.toUpperCase()}`);
    tile.addEventListener("click", () => {
      if (round.spellSelections.length >= currentQuestion.word.length || round.spellSelections.includes(index)) return;
      round.spellSelections.push(index);
      updateSpellingSlots();
    });
    bank.append(tile);
  });
  updateSpellingSlots();
}

function updateSpellingSlots() {
  const slots = $(".spelling-slots");
  const bank = $(".letter-bank");
  if (!slots || !bank) return;
  slots.replaceChildren();
  for (let index = 0; index < currentQuestion.word.length; index += 1) {
    const slot = document.createElement("span");
    slot.className = "spelling-slot";
    const bankIndex = round.spellSelections[index];
    slot.textContent = bankIndex === undefined ? "_" : currentQuestion.letterBank[bankIndex].toUpperCase();
    slots.append(slot);
  }
  [...bank.children].forEach((tile, index) => { tile.disabled = round.spellSelections.includes(index); });
}

function useHint() {
  const correctLetterIndex = round.spellSelections.length;
  if (correctLetterIndex >= currentQuestion.word.length - 1) return;
  const expected = currentQuestion.word[correctLetterIndex].toLowerCase();
  const index = currentQuestion.letterBank.findIndex((letter, bankIndex) => letter.toLowerCase() === expected && !round.spellSelections.includes(bankIndex));
  if (index >= 0) {
    round.spellSelections.push(index);
    round.hintCount += 1;
    $(".spelling-actions .button-secondary").textContent = `提示 −${round.hintCount * 30} 分`;
    updateSpellingSlots();
  }
}

function submitAnswer(isCorrect, selectedButton = null) {
  if (!round || round.answered) return;
  round.answered = true;
  const q = currentQuestion;
  let points = 0;
  if (isCorrect) {
    round.combo += 1;
    round.maxCombo = Math.max(round.maxCombo, round.combo);
    round.correct += 1;
    points = Math.max(20, 100 + (round.combo - 1) * 25 - round.hintCount * 30);
    round.score += points;
    state.mastered = [...new Set([...state.mastered, q.id])];
    state.wrong = state.wrong.filter((id) => id !== q.id);
  } else {
    round.combo = 0;
    round.wrong += 1;
    if (!state.wrong.includes(q.id)) state.wrong.push(q.id);
  }
  round.records.push({ wordId: q.id, correct: isCorrect, points });
  round.points = points;
  if (selectedButton) selectedButton.classList.add(isCorrect ? "correct" : "incorrect");
  $$(".answer-option").forEach((button) => {
    button.disabled = true;
    const optionIndex = Number(button.dataset.optionIndex);
    if (Number.isInteger(optionIndex) && q.options[optionIndex]?.correct) button.classList.add("correct");
  });
  const feedback = $("#answer-feedback");
  feedback.classList.add(isCorrect ? "is-correct" : "is-incorrect");
  const title = document.createElement("strong");
  title.textContent = isCorrect ? `答對了！ +${points} 分` : `正確答案：${q.word}（${q.zh}）`;
  const example = document.createElement("p");
  example.textContent = q.example;
  feedback.replaceChildren(title, example);
  feedback.hidden = false;
  $("#next-question").textContent = round.index === round.questions.length - 1 ? "查看本局成績 →" : "下一題 →";
  $("#next-question").hidden = false;
  $("#round-progress").style.width = `${((round.index + 1) / round.questions.length) * 100}%`;
  $("#quiz-score").textContent = `${round.score} 分`;
  saveState();
}

function nextQuestion() {
  if (!round?.answered) return;
  round.index += 1;
  round.answered = false;
  round.hintCount = 0;
  renderQuestion();
}

function finishRound() {
  if (!round) return;
  state.totalScore += round.score;
  state.bestRoundScore = Math.max(state.bestRoundScore, round.score);
  state.roundsCompleted += 1;
  saveState();
  const total = round.questions.length;
  const accuracy = total ? Math.round((round.correct / total) * 100) : 0;
  $("#result-summary").textContent = round.reviewOnly ? "錯詞重溫完成，繼續保持！" : `${LEVEL_NAMES[round.level]} · ${MODE_NAMES[round.mode]} · 最高連中 ${round.maxCombo} 題`;
  $("#result-score").textContent = round.score.toLocaleString();
  $("#result-correct").textContent = `${round.correct} / ${total}`;
  $("#result-accuracy").textContent = `${accuracy}%`;
  $("#review-errors").hidden = round.wrong === 0;
  renderHome();
  setView("result-view");
}

function renderReview() {
  const entries = words.filter((word) => state.wrong.includes(word.id));
  $("#review-count").textContent = entries.length ? `${entries.length} 個詞需要再練習` : "暫時沒有錯詞，完成闖關後答錯的單字會在這裡。";
  const list = $("#review-list");
  list.replaceChildren();
  if (!entries.length) list.append(emptyMessage("做得好！目前沒有需要重溫的錯詞。"));
  entries.forEach((word) => list.append(makeWordCard(word, true)));
  $("#review-start").hidden = entries.length === 0;
  setView("review-view");
}

function renderDictionary() {
  const query = $("#dictionary-search").value.trim().toLocaleLowerCase();
  const filter = activeDictionaryFilter;
  let results = words.filter((word) => {
    const matchesFilter = filter === "all" || (filter.startsWith("lv") && word.level === Number(filter.slice(2))) || (filter === "mastered" && state.mastered.includes(word.id)) || (filter === "wrong" && state.wrong.includes(word.id));
    const matchesQuery = !query || `${word.word} ${word.zh} ${word.pos}`.toLocaleLowerCase().includes(query);
    return matchesFilter && matchesQuery;
  });
  $("#dictionary-count").textContent = `找到 ${results.length.toLocaleString()} 個詞彙`;
  const total = results.length;
  results = results.slice(0, dictionaryLimit);
  const list = $("#dictionary-results");
  list.replaceChildren();
  if (!results.length) list.append(emptyMessage("找不到符合條件的詞彙。"));
  results.forEach((word) => list.append(makeWordCard(word, false)));
  $("#load-more-words").hidden = total <= dictionaryLimit;
  renderDictionaryFilters();
}

function renderDictionaryFilters() {
  const filters = [["all", "全部"], ...dataset.levels.map((level) => [`lv${level.id}`, `Lv ${level.id}`]), ["mastered", "已掌握"], ["wrong", "錯詞"]];
  const host = $("#dictionary-filters");
  host.replaceChildren();
  for (const [id, label] of filters) {
    const chip = makeButton(label, "filter-chip");
    chip.setAttribute("aria-pressed", String(activeDictionaryFilter === id));
    chip.addEventListener("click", () => { activeDictionaryFilter = id; dictionaryLimit = 30; renderDictionary(); });
    host.append(chip);
  }
}

function makeWordCard(word, review = false) {
  const card = document.createElement("article");
  card.className = "word-card";
  const top = document.createElement("div");
  top.className = "word-card-top";
  const wordEl = document.createElement("strong"); wordEl.textContent = word.word;
  const pos = document.createElement("span"); pos.className = "pos"; pos.textContent = word.pos;
  const level = document.createElement("span"); level.className = "word-level"; level.textContent = `Lv ${word.level} · ${LEVEL_NAMES[word.level]}`;
  top.append(wordEl, pos, level);
  const meaning = document.createElement("p"); meaning.className = "word-meaning"; meaning.textContent = word.zh;
  const example = document.createElement("p"); example.className = "word-example"; example.textContent = word.example;
  card.append(top, meaning, example);
  if (review) {
    const row = document.createElement("div"); row.className = "word-card-top"; row.style.marginTop = "11px";
    const speak = makeButton("朗讀單字", "quiet-button");
    speak.addEventListener("click", () => speakEnglish(word.word));
    const mastered = makeButton("標記已掌握", "quiet-button");
    mastered.addEventListener("click", () => { state.mastered = [...new Set([...state.mastered, word.id])]; state.wrong = state.wrong.filter((id) => id !== word.id); saveState(); renderReview(); renderHome(); });
    row.append(speak, mastered); card.append(row);
  }
  return card;
}

function emptyMessage(text) {
  const node = document.createElement("p"); node.className = "empty-state"; node.textContent = text; return node;
}

function makeButton(text, className) {
  const button = document.createElement("button"); button.type = "button"; button.className = className; button.textContent = text; return button;
}

function speakEnglish(text) {
  if (!("speechSynthesis" in window)) {
    window.alert("此瀏覽器暫不支援語音朗讀。");
    return;
  }
  window.speechSynthesis.cancel();
  const utterance = new SpeechSynthesisUtterance(text);
  const voices = window.speechSynthesis.getVoices();
  const voice = ["en-HK", "en-GB", "en-US", "en-AU"].map((lang) => voices.find((item) => item.lang.toLowerCase() === lang.toLowerCase())).find(Boolean);
  if (voice) utterance.voice = voice;
  utterance.lang = voice?.lang || "en-GB";
  utterance.rate = .9;
  window.speechSynthesis.speak(utterance);
}

function openPause() {
  if (pauseOverlay || !round) return;
  pauseOverlay = document.createElement("div"); pauseOverlay.className = "pause-overlay";
  const card = document.createElement("div"); card.className = "pause-card surface";
  const title = document.createElement("h2"); title.textContent = "已暫停";
  const note = document.createElement("p"); note.className = "muted"; note.textContent = "休息一下，準備好再繼續。";
  const actions = document.createElement("div"); actions.className = "pause-actions";
  const resume = makeButton("繼續練習", "button button-primary button-wide"); resume.addEventListener("click", closePause);
  const quit = makeButton("返回首頁", "button button-quiet button-wide"); quit.addEventListener("click", () => { closePause(); setView("home-view"); renderHome(); });
  actions.append(resume, quit); card.append(title, note, actions); pauseOverlay.append(card); document.body.append(pauseOverlay);
}

function closePause() { pauseOverlay?.remove(); pauseOverlay = null; }

function wireEvents() {
  $("#mode-select").addEventListener("change", (event) => { state.selectedMode = event.target.value; saveState(); });
  $("#start-round").addEventListener("click", () => startRound());
  $("#quit-round").addEventListener("click", () => { if (window.confirm("返回首頁並結束這局？本局尚未完成的分數不會計算。")) { setView("home-view"); renderHome(); } });
  $("#pause-round").addEventListener("click", openPause);
  $("#next-question").addEventListener("click", nextQuestion);
  $("#nav-review").addEventListener("click", renderReview);
  $("#nav-dictionary").addEventListener("click", () => { dictionaryLimit = 30; $("#dictionary-search").value = ""; activeDictionaryFilter = "all"; renderDictionary(); setView("dictionary-view"); });
  $$(".back-home").forEach((button) => button.addEventListener("click", () => { renderHome(); setView("home-view"); }));
  $("#review-start").addEventListener("click", () => startRound(0, "mixed", true));
  $("#review-errors").addEventListener("click", renderReview);
  $("#play-again").addEventListener("click", () => startRound(round.level || state.selectedLevel, round.mode, false));
  $("#result-home").addEventListener("click", () => { renderHome(); setView("home-view"); });
  $("#dictionary-search").addEventListener("input", () => { dictionaryLimit = 30; renderDictionary(); });
  $("#load-more-words").addEventListener("click", () => { dictionaryLimit += 30; renderDictionary(); });
  $("#speak-question").addEventListener("click", () => currentQuestion && speakEnglish(currentQuestion.word));
  $("#speak-example").addEventListener("click", () => currentQuestion && speakEnglish(currentQuestion.example));
  document.addEventListener("keydown", (event) => {
    if (event.key === "Escape" && !$("#quiz-view").hidden) pauseOverlay ? closePause() : openPause();
    if (event.key === "Enter" && round?.answered && !pauseOverlay) nextQuestion();
  });
}

async function init() {
  try {
    const response = await fetch("vocab.json", { cache: "no-cache" });
    if (!response.ok) throw new Error(`Vocabulary load failed (${response.status})`);
    dataset = await response.json();
    words = dataset.words;
    if (words.length !== 2000 || dataset.levels.length !== 5 || words.some((word) => !word.word || !word.zh || !word.example)) {
      throw new Error("The vocabulary dataset failed its integrity check.");
    }
    state = loadState();
    wireEvents();
    renderHome();
    setView("home-view");
  } catch (error) {
    console.error(error);
    const main = $("#app-main");
    main.innerHTML = "<section class='view surface' style='padding:28px'><h1>未能載入詞庫</h1><p>請重新整理頁面；如問題持續，請稍後再試。</p></section>";
  }
}

init();
