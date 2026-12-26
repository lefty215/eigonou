// 「句」トレーニング（上級）の見本。問題はアプリの教材（content/output/append-questions.json）から取ったもの。
// 並びは [足す内容, 答え, 間違い, 種類]。
const DECK = [
  {"core": "We watched a movie", "steps": [["犬についての", "about a dog", "at a dog", "about"], ["飼い主を待つ", "that waits for its owner", "what waits for its owner", "that-rel"], ["駅で", "at a station", "on a station", "at"], ["10年間", "for ten years", "since ten years", "for-time"]]},
  {"core": "He gave his seat", "steps": [["おばあさんに", "to an old woman", "at an old woman", "to"], ["重いかばんを持った", "who had a heavy bag", "which had a heavy bag", "who"], ["電車が動き出したときに", "when the train started moving", "when did the train start moving", "when"], ["朝に", "in the morning", "at the morning", "in-time"]]},
  {"core": "I read a book", "steps": [["友だちがくれた", "that my friend gave me", "that my friend gave it me", "that-rel"], ["電車の中で", "on the train", "at the train", "on"], ["この前の日曜日に", "last Sunday", "in last Sunday", "time"], ["音楽を聴きながら", "while I was listening to music", "during I was listening to music", "while"]]},
];
// 間違えたとき、その文のあとに出す似た例。
const SIMILAR = {
  "at": {"core": "He is standing", "steps": [["入口で", "at the door", "to the door", "at"]]},
  "on": {"core": "I saw your phone", "steps": [["テーブルの上に", "on the table", "at the table", "on"]]},
  "in-time": {"core": "We go camping", "steps": [["夏に", "in summer", "on summer", "in-time"]]},
  "for-time": {"core": "Please wait", "steps": [["10分", "for ten minutes", "since ten minutes", "for-time"]]},
  "to": {"core": "I gave the ticket", "steps": [["彼に", "to him", "at him", "to"]]},
  "about": {"core": "They told me", "steps": [["その計画について", "about the plan", "at the plan", "about"]]},
  "who": {"core": "I have a friend", "steps": [["パリに住んでいる", "who lives in Paris", "which lives in Paris", "who"]]},
  "that-rel": {"core": "This is the cake", "steps": [["私が作った", "that I made", "that I made it", "that-rel"]]},
  "when": {"core": "Call me", "steps": [["着いたら", "when you arrive", "when do you arrive", "when"]]},
  "while": {"core": "I cooked dinner", "steps": [["彼女が寝ているあいだに", "while she was sleeping", "during she was sleeping", "while"]]},
  "time": {"core": "I saw him", "steps": [["昨日の夜", "last night", "in last night", "time"]]},
};

const demo = document.querySelector("#demo");
const sentence = demo.querySelector(".sentence");
const cue = demo.querySelector(".cue");
const choices = demo.querySelector(".choices");
const count = demo.querySelector(".count");
const kind = demo.querySelector(".kind");

let queue, step, answered, correct, similar, usedGroups;

function start() {
  queue = [...DECK];
  step = answered = correct = 0;
  similar = [];
  usedGroups = new Set();
  show();
}

function button(label, onClick) {
  const element = document.createElement("button");
  element.type = "button";
  element.textContent = label;
  element.addEventListener("click", onClick);
  return element;
}

function show() {
  const question = queue[0];
  const [hint, answer, wrong] = question.steps[step];
  sentence.lang = "en";
  sentence.textContent = [question.core, ...question.steps.slice(0, step).map((item) => item[1])].join(" ");
  cue.textContent = `＋ ${hint}`;
  count.textContent = `${answered}問`;
  kind.textContent = question.steps.length === 1 ? "似た例" : "";
  const labels = Math.random() < 0.5 ? [answer, wrong] : [wrong, answer];
  choices.lang = "en";
  choices.replaceChildren(...labels.map((label) => button(label, () => pick(label))));
}

function pick(label) {
  const question = queue[0];
  const [, answer, , group] = question.steps[step];
  const isCorrect = label === answer;
  const isLast = step === question.steps.length - 1;
  for (const element of choices.children) {
    element.disabled = true;
    if (element.textContent === answer) element.className = "right";
    else if (element.textContent === label) element.className = "wrong";
  }
  const added = document.createElement("span");
  added.textContent = ` ${answer}`;
  sentence.append(added, isLast ? "." : "");
  answered += 1;
  count.textContent = `${answered}問`;
  if (isCorrect) correct += 1;
  else if (SIMILAR[group] && !usedGroups.has(group)) {
    usedGroups.add(group);
    similar.push(SIMILAR[group]);
  }
  // 待ち時間はアプリと同じ。長い文ができたときだけ、読み返せるように延ばす（アプリは0.9秒）。
  setTimeout(advance, isLast && question.steps.length > 1 ? 2200 : !isCorrect ? 1600 : isLast ? 900 : 550);
}

function advance() {
  step += 1;
  if (step === queue[0].steps.length) {
    queue = [...similar, ...queue.slice(1)];
    similar = [];
    step = 0;
  }
  if (queue.length) show();
  else finish();
}

function finish() {
  sentence.lang = choices.lang = "ja";
  sentence.textContent = `${answered}問を捌きました`;
  cue.textContent = `一度で正解：${correct}問`;
  count.textContent = kind.textContent = "";
  choices.replaceChildren(button("もう一度", start));
}

start();
