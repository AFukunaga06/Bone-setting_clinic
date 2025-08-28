const taskInput = document.getElementById('task-input');
const addButton = document.getElementById('add-button');
const taskList = document.getElementById('task-list');

function createTaskElement(text) {
  const li = document.createElement('li');
  li.className = 'task-item';
  const span = document.createElement('span');
  span.className = 'task-text';
  span.textContent = text;
  const deleteBtn = document.createElement('button');
  deleteBtn.className = 'delete-button';
  deleteBtn.textContent = '×';
  deleteBtn.addEventListener('click', e => {
    e.stopPropagation();
    li.remove();
    saveTasks();
  });
  li.addEventListener('click', () => {
    li.classList.toggle('completed');
    saveTasks();
  });
  li.appendChild(span);
  li.appendChild(deleteBtn);
  return li;
}

function addTask() {
  const text = taskInput.value.trim();
  if (!text) return;
  const taskElement = createTaskElement(text);
  taskList.appendChild(taskElement);
  taskInput.value = '';
  saveTasks();
}

function saveTasks() {
  const tasks = [];
  taskList.querySelectorAll('.task-item').forEach(item => {
    tasks.push({
      text: item.querySelector('.task-text').textContent,
      completed: item.classList.contains('completed')
    });
  });
  localStorage.setItem('tasks', JSON.stringify(tasks));
}

function loadTasks() {
  const tasks = JSON.parse(localStorage.getItem('tasks') || '[]');
  tasks.forEach(task => {
    const element = createTaskElement(task.text);
    if (task.completed) element.classList.add('completed');
    taskList.appendChild(element);
  });
}

addButton.addEventListener('click', addTask);
taskInput.addEventListener('keypress', e => {
  if (e.key === 'Enter') addTask();
});

loadTasks();