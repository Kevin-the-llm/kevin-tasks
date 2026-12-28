"""The numbers that keep lists and tasks in the order the person chose.

There are gaps between them, so that moving one thing changes only that thing.
"""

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


def spread_out(ids):
    """Returns a new position for each of the ids, in their order."""
    positions = {}
    for index, one_id in enumerate(ids):
        positions[one_id] = (index + 1) * STEP
    return positions
