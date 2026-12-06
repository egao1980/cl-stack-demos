"""The coverage demo's sample library, line for line as sample/src/grades.lisp."""


# Well tested: every branch has a test.
def grade(score):
    """The letter for a 0-100 SCORE."""
    if score >= 90:
        return "a"
    elif score >= 75:
        return "b"
    elif score >= 50:
        return "c"
    else:
        return "f"


# Tested, but never with a zero divisor: the first branch is never taken.
def safe_ratio(a, b):
    """A / B, or None when B is zero."""
    if b == 0:
        return None
    else:
        return a / b


# No test at all.
def grade_label(letter):
    """A word for LETTER."""
    return {"a": "excellent", "b": "good", "c": "pass"}.get(letter, "fail")
