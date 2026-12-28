"""Why the store did not do what it was asked."""


class NotFound(Exception):
    """There is no such thing, it was deleted, or it is somebody else's."""


class NotRepeating(Exception):
    """Only a repeating task can do this."""


class Refused(Exception):
    """The change does not fit with what is there. The code is one of the API's."""

    def __init__(self, code):
        super().__init__(code)
        self.code = code
