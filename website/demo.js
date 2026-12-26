const chunks = ['I found a book', 'on the table', 'by the window.'];
const panel = document.querySelector('#demo');
const startButton = document.querySelector('#try-demo');
const nextButton = document.querySelector('#demo-next');
const chunkText = document.querySelector('#chunk');
const stepLabel = document.querySelector('#step-label');
const question = document.querySelector('#demo-question');
const choices = document.querySelector('#demo-choices');
const feedback = document.querySelector('#demo-feedback');
const progress = [...panel.querySelectorAll('.demo-progress span')];
const optionButtons = [...choices.querySelectorAll('button')];
let step = 0;
let phase = 'reading';

function labelButton(text) {
  nextButton.firstChild.textContent = text + ' ';
}

function showChunk() {
  phase = 'reading';
  panel.dataset.phase = phase;
  chunkText.hidden = false;
  chunkText.textContent = chunks[step];
  stepLabel.textContent = `${step + 1} / ${chunks.length}`;
  progress.forEach((segment, index) => segment.classList.toggle('current', index <= step));
  question.hidden = true;
  choices.hidden = true;
  feedback.hidden = true;
  nextButton.hidden = false;
  labelButton(step === chunks.length - 1 ? '内容を確かめる' : '次のまとまりへ');
}

function showQuestion() {
  phase = 'question';
  panel.dataset.phase = phase;
  chunkText.hidden = true;
  stepLabel.textContent = '内容確認';
  question.hidden = false;
  choices.hidden = false;
  nextButton.hidden = true;
  optionButtons.forEach((button) => { button.disabled = false; });
  optionButtons[0].focus();
}

function showResult(correct) {
  phase = 'result';
  panel.dataset.phase = phase;
  stepLabel.textContent = '結果';
  question.hidden = true;
  choices.hidden = true;
  chunkText.hidden = false;
  chunkText.textContent = chunks.join(' ');
  feedback.hidden = false;
  feedback.textContent = `${correct ? '正解です。' : '正解は「窓のそばのテーブルの上」です。'} 窓のそばのテーブルの上に本を見つけた。`;
  nextButton.hidden = false;
  labelButton('もう一度読む');
  nextButton.focus();
}

nextButton.addEventListener('click', () => {
  if (phase === 'result') {
    step = 0;
    showChunk();
  } else if (step < chunks.length - 1) {
    step += 1;
    showChunk();
  } else {
    showQuestion();
  }
});

optionButtons.forEach((button) => {
  button.addEventListener('click', () => showResult(button.dataset.choice === 'table'));
});

startButton.addEventListener('click', () => {
  step = 0;
  showChunk();
  panel.scrollIntoView({ block: 'nearest' });
  nextButton.focus({ preventScroll: true });
});

startButton.hidden = false;
showChunk();
