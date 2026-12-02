'use strict';

const preview = document.querySelector('#code-preview');
const swiftPreview = preview.innerHTML;
const webPreview = `<span class="syntax-keyword">type</span> <span class="syntax-type">Workspace</span> = {
  name: <span class="syntax-type">string</span>;
  ready: <span class="syntax-type">boolean</span>;
};

<span class="syntax-keyword">const</span> workspace: <span class="syntax-type">Workspace</span> = {
  name: <span class="syntax-string">"My workspace"</span>,
  ready: <span class="syntax-keyword">true</span>,
};

<span class="syntax-keyword">function</span> hello() {
  <span class="syntax-keyword">return</span> <span class="syntax-string">"Hello, world."</span>;
}

<span class="syntax-comment">// Start with an idea.</span>
console.log(hello());`;
const consoleOutput = document.querySelector('#preview-console');
let currentFile = 'swift';

function resetPreview() {
  preview.innerHTML = currentFile === 'swift' ? swiftPreview : webPreview;
  document.querySelector('#language-label').textContent = currentFile === 'swift' ? 'Swift' : 'TypeScript';
  document.querySelector('#line-numbers').innerHTML = Array.from({ length: 16 }, (_, index) => index + 1).join('<br>');
  consoleOutput.hidden = true;
}

document.querySelectorAll('[data-file]').forEach(button => {
  button.addEventListener('click', () => {
    currentFile = button.dataset.file;
    document.querySelectorAll('[data-file]').forEach(tab => {
      const active = tab === button;
      tab.classList.toggle('active', active);
      tab.setAttribute('aria-pressed', String(active));
    });
    resetPreview();
  });
});

document.querySelectorAll('[data-insert]').forEach(button => {
  button.addEventListener('click', () => {
    // Keep sample input as text so the preview never interprets it as HTML.
    preview.append(document.createTextNode('\n' + button.dataset.insert));
    const lines = preview.textContent.split('\n').length;
    document.querySelector('#line-numbers').innerHTML = Array.from({ length: lines }, (_, index) => index + 1).join('<br>');
    document.querySelector('.code-surface').scrollTop = document.querySelector('.code-surface').scrollHeight;
    consoleOutput.hidden = false;
    consoleOutput.textContent = `Inserted ${button.dataset.insert} into the preview.`;
  });
});

document.querySelector('#reset-preview').addEventListener('click', resetPreview);
document.querySelector('#run-preview').addEventListener('click', () => {
  consoleOutput.hidden = false;
  consoleOutput.textContent = 'Demo output · Hello, world.';
});
