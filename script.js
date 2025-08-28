document.addEventListener('DOMContentLoaded', () => {
    const todoInput = document.getElementById('todo-input');
    const addButton = document.getElementById('add-button');
    const todoList = document.getElementById('todo-list');

    // TODOアイテムを追加する関数
    const addTodoItem = (todoText, isCompleted = false) => {
        const listItem = document.createElement('li');
        if (isCompleted) {
            listItem.classList.add('completed');
        }

        const todoSpan = document.createElement('span');
        todoSpan.textContent = todoText;
        listItem.appendChild(todoSpan);

        const buttonContainer = document.createElement('div');

        const completeButton = document.createElement('button');
        completeButton.textContent = isCompleted ? '未完了に戻す' : '完了';
        completeButton.classList.add('complete-button');
        completeButton.addEventListener('click', () => {
            listItem.classList.toggle('completed');
            saveTodos();
            completeButton.textContent = listItem.classList.contains('completed') ? '未完了に戻す' : '完了';
        });
        buttonContainer.appendChild(completeButton);

        const deleteButton = document.createElement('button');
        deleteButton.textContent = '削除';
        deleteButton.addEventListener('click', () => {
            todoList.removeChild(listItem);
            saveTodos();
        });
        buttonContainer.appendChild(deleteButton);

        listItem.appendChild(buttonContainer);
        todoList.appendChild(listItem);
    };

    // TODOを保存する関数
    const saveTodos = () => {
        const todos = [];
        todoList.querySelectorAll('li').forEach(item => {
            todos.push({
                text: item.querySelector('span').textContent,
                completed: item.classList.contains('completed')
            });
        });
        localStorage.setItem('todos', JSON.stringify(todos));
    };

    // TODOを読み込む関数
    const loadTodos = () => {
        const todos = JSON.parse(localStorage.getItem('todos')) || [];
        todos.forEach(todo => addTodoItem(todo.text, todo.completed));
    };

    // 追加ボタンのイベントリスナー
    addButton.addEventListener('click', () => {
        const todoText = todoInput.value.trim();
        if (todoText !== '') {
            addTodoItem(todoText);
            todoInput.value = '';
            saveTodos();
        }
    });

    // EnterキーでTODOを追加
    todoInput.addEventListener('keypress', (e) => {
        if (e.key === 'Enter') {
            addButton.click();
        }
    });

    // ページ読み込み時にTODOを読み込む
    loadTodos();
});