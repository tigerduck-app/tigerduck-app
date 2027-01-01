"""NTUST course selection: the enrolled course numbers and each period's room.

D01 lists the term in session. D03 appears once the next term's selection opens and lists that term.
D02 is the summer list, whose link the menu has shown without a term so far.
Under each list stands a timetable, one row per period and one column per weekday, whose cells read
`course name<br>room<br>...`. It names no course number, so a room is matched through the names in
the list. The course query (querycourse.ntust.edu.tw) has no room for the next term yet.
"""

from __future__ import annotations

import html
import re
import sys

from api import load_creds
from api.ntust.sso import DEFAULT_DB_PATH, NtustSsoBridge

COURSE_SELECTION_ROOT_URL = "https://courseselection.ntust.edu.tw/"
COURSE_LIST_URL = "https://courseselection.ntust.edu.tw/ChooseList/D01/D01"
MENU_LINK_PATTERN = re.compile(r'href="(/ChooseList/(D\d+)/D\d+)"[^>]*>([^<]*)')
PERIODS = ("1", "2", "3", "4", "5", "6", "7", "8", "9", "10", "A", "B", "C", "D")
COURSE_NO_PATTERN = re.compile(r"<tr>\s*<td>\s*((?:3[A-Z]{2}|[A-Z]{2}|3[A-Z])[A-Z0-9]{6,7})\s*</td>")


def _text(fragment: str) -> str:
    return " ".join(html.unescape(re.sub(r"<[^>]+>", " ", fragment)).split())


def parse_rooms(page: str) -> dict[str, dict[str, str]]:
    """Rooms by course number, then by `weekday-period` with Monday as 1."""
    page = re.sub(r"<!--.*?-->", "", page, flags=re.S)
    rows = [
        re.findall(r"<td[^>]*>([\s\S]*?)</td>", row)
        for row in re.findall(r"<tr[^>]*>([\s\S]*?)</tr>", page)
    ]
    numbers: dict[str, list[str]] = {}
    for cells in rows:
        if len(cells) > 1 and COURSE_NO_PATTERN.match(f"<tr><td>{_text(cells[0])}</td>"):
            numbers.setdefault(_text(cells[1]), []).append(_text(cells[0]))
    rooms: dict[str, dict[str, str]] = {}
    for cells in rows:
        if len(cells) != 9 or (period := _text(cells[0])) not in PERIODS:
            continue
        for day, cell in enumerate(cells[2:], start=1):
            lines = [_text(line) for line in re.split(r"</?br\s*/?>", cell, flags=re.I)]
            for name, room in zip(lines, lines[1:]):
                if room and len(numbers.get(name, [])) == 1:
                    rooms.setdefault(numbers[name][0], {})[f"{day}-{period}"] = room
    return rooms


def _self_check() -> None:
    empty = "<td></td>" * 5
    page = f"""
    <tr> <td>CS1010001 </td><td> A &amp; B </td></tr><tr><td>GE1010002</td><td>C</td></tr>
    <tr><td>GE1010003</td><td>C</td></tr><tr><td>PE1010004</td><td>D</td></tr>
    <tr><td>1</td><td>08:10<br />09:00</td><td>A &amp; B<br>TR-313<br> <span></span> </td><td>C<br>TR-1<br></td>{empty}</tr>
    <tr><td>A</td><td>18:25</td><td>D<br><br></td><td>A &amp; B<br> IB-609 <br></td>{empty}</tr>
    """
    assert parse_rooms(page) == {"CS1010001": {"1-1": "TR-313", "2-A": "IB-609"}}
    print("self-check OK")


class NtustCourseSelectionClient:
    def __init__(
        self,
        student_id: str,
        password: str,
        db_path=DEFAULT_DB_PATH,
    ) -> None:
        self._bridge = NtustSsoBridge(student_id, password, db_path)
        self._logged_in = False

    def __enter__(self) -> "NtustCourseSelectionClient":
        return self

    def __exit__(self, *exc: object) -> None:
        self._bridge.close()

    def login(self) -> bool:
        if not self._logged_in:
            self._logged_in = self._bridge.ensure_service_login(
                COURSE_SELECTION_ROOT_URL,
            )
        return self._logged_in

    def get_class_table(self, url: str = COURSE_LIST_URL) -> str:
        if not self.login():
            raise RuntimeError("Login failed")
        resp = self._bridge.open(url)
        if "ssoam2.ntust.edu.tw" in str(resp.url):
            raise RuntimeError("Redirected back to SSO while fetching class table")
        return resp.text

    def cookie_dict(self) -> dict[str, str]:
        return self._bridge.cookie_dict()

    def cookie_detail(self) -> list[dict]:
        return self._bridge.cookie_detail()


if __name__ == "__main__":
    if "--self-check" in sys.argv:
        _self_check()
        raise SystemExit(0)
    sid, pwd = load_creds()
    with NtustCourseSelectionClient(sid, pwd) as client:
        print("login =", client.login())
        page = client.get_class_table()
        print(COURSE_NO_PATTERN.findall(page), parse_rooms(page))
        for path, number, label in MENU_LINK_PATTERN.findall(page):
            if number != "D01":
                other = client.get_class_table(COURSE_SELECTION_ROOT_URL + path.lstrip("/"))
                print(_text(label), COURSE_NO_PATTERN.findall(other), parse_rooms(other))
