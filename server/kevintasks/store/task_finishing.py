"""Finishes tasks, and opens them again."""

import dataclasses


class TaskFinisher:
    """Changes whether tasks are finished. Each call returns every task that
    changed, or the task as it is when nothing did."""

    def __init__(self, tasks):
        self.tasks = tasks

    def complete(self, user_id, task_id):
        """Finishes a task and its open subtasks at the same moment."""
        with self.tasks.database.transaction():
            task = self.tasks.get(user_id, task_id)
            if task.completed_at is not None:
                return [task]
            completed_at = self.tasks.now()
            finished = [self.tasks.save(user_id, dataclasses.replace(task, completed_at=completed_at))]
            for subtask in self.tasks.list_subtasks(task_id):
                if subtask.completed_at is None:
                    finished_subtask = dataclasses.replace(subtask, completed_at=completed_at)
                    finished.append(self.tasks.save(user_id, finished_subtask))
            return finished

    def reopen(self, user_id, task_id):
        """Opens a task, with its parent and the subtasks finished together with it."""
        with self.tasks.database.transaction():
            task = self.tasks.get(user_id, task_id)
            if task.completed_at is None:
                return [task]
            opened = [self.tasks.save(user_id, dataclasses.replace(task, completed_at=None))]
            for subtask in self.tasks.list_subtasks(task_id):
                if subtask.completed_at == task.completed_at:
                    opened.append(
                        self.tasks.save(user_id, dataclasses.replace(subtask, completed_at=None)))
            if task.parent_id is not None:
                opened.append(self.tasks.open_parent(user_id, task.parent_id))
            return opened
