"""The numbers that keep lists and tasks in the order the person chose.

There are gaps between them, so that moving one thing changes only that thing.
"""

from .problems import NotFound

STEP = 1024


def position_after(previous, following):
    """Returns the number in the middle of two others.

    Either can be None, for the start and the end. Returns None when there is no
    room: the caller then calls spread_out() and asks again."""
    if previous is None and following is None:
        return STEP
    if previous is None:
        return following - STEP
    if following is None:
        return previous + STEP
    middle = (previous + following) // 2
    if middle == previous:
        return None
    return middle


def place_after(others, previous_id):
    """Returns the position between previous_id and what follows it, or None without
    room. others are lists or tasks in their order. None as previous_id means first."""
    previous_position = None
    following = others
    if previous_id is not None:
        ids = [other.id for other in others]
        if previous_id not in ids:
            raise NotFound()
        index = ids.index(previous_id)
        previous_position = others[index].position
        following = others[index + 1:]
    following_position = following[0].position if following else None
    return position_after(previous_position, following_position)


def spread_out(ids):
    """Returns a new position for each of the ids, in their order."""
    positions = {}
    for index, one_id in enumerate(ids):
        positions[one_id] = (index + 1) * STEP
    return positions
