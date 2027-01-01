"""Classroom occupancy probe for cour01.ntust.edu.tw (room booking system).

The site answers "what is each room doing today" as an ASP.NET WebForms
DataGrid. Three things bite, in the order you hit them.

## 1. OIDC with response_mode=form_post

`classroom_usecondition.aspx` bounces straight into the handshake, so there is
no need to enter through `Index.aspx`. The last leg is the catch: ssoam2 does
not 302 the authorization code back. It returns an HTML page holding a
self-submitting form, so following redirects alone never reaches the end —
that form has to be POSTed explicitly. A form is only the bridge when it
carries `code` or `id_token`; the "please log in again" page also has an
action and a pile of inputs, and mistaking it for the bridge turns an expired
session into a parse failure further down.

Cookies must be attached at *every* hop of the chain, not just the first
request: the leg towards ssoam2 needs `AuthServer`, and `SSO_login.aspx` sets
`OpenIdConnect.nonce.*` which `signin-oidc` needs to validate the code. httpx
carries the jar through redirects, so `follow_redirects=True` is safe here.

## 2. Postback order is not optional

The building dropdown is empty on the freshly loaded page. Posting a building
code before the campus has been chosen fails `__EVENTVALIDATION`, and the site
answers with an **HTTP 500 runtime error page** rather than an empty result —
which parses as "no grid" and looks like a transient failure. Select the
campus first so the site renders the building options; after that the campus,
building and date can all ride in one postback. A campus with no building
needs no such step: the date's postback from the fresh query page takes it.

The site answers one session's requests one at a time, 1 to 4 seconds each on
2027-01-01 with the transfer itself about 0.01 s and no rate limit met. One
building's grid takes as long as a page of 50 rooms, so the app reads every
page of the campus rather than building by building. After the term ends the
site repeats its timetable: a free room is free, a class may not meet.

The ASP.NET Calendar's postback argument is days since 2000-01-01, computed in
UTC so a DST boundary cannot shift it by a day.

The ViewState survives reuse: repeated queries for different buildings and
dates on the same session work, so the campus-selected page is worth keeping.
Failure is benign — the site returns a page with no grid and the caller can
redo the handshake.

## 3. The grid

Paging targets look like `showinfo_grd$_ctl54$_ctl1`, and the middle number is
derived from the row count — it becomes `_ctl42` on page two. It has to be
read out of the pager HTML, never hardcoded.

A slot writes the course and the teacher with a stray `</br>` between them,
and an empty slot holds only that tag. `html.parser` drops an end tag that has
no start tag, so `parse_grid` turns it into `<br>` first, as HTML5 parsers do.

`parse_grid` distinguishes two things that must not collapse into one value:
no grid at all (`None`, a failure — a login page or the 500 error page) versus
a grid with no data rows (`[]`, legitimate — weekends, and MA, RB and the HHC
campus on weekdays too, which is not the same as "everything is free"). A
holiday returns the normal weekly timetable.
"""

from __future__ import annotations

import json
import logging
import re
import sys
from datetime import UTC, date, datetime
from typing import Any
from urllib.parse import urljoin

from bs4 import BeautifulSoup, Comment, NavigableString

from api import load_creds
from api.ntust.sso import NtustSsoBridge

HOST = "https://cour01.ntust.edu.tw"
QUERY_URL = f"{HOST}/classroom_user/classroom_usecondition.aspx"

CAMPUS_SELECT = "DropdownCampusListID"
BUILDING_SELECT = "DropDownBuildingListID"
CALENDAR_ID = "date_cal"
GRID_ID = "showinfo_grd"

SECTION_COUNT = 14
CALENDAR_EPOCH = datetime(2000, 1, 1, tzinfo=UTC)
MAX_PAGES = 20

DO_POSTBACK = re.compile(r"__doPostBack\('([^']*)','([^']*)'\)")
STRAY_BR = re.compile(r"</br\s*>", re.IGNORECASE)
# Parts of the words for a booking: confirmed, pending, applied for, under
# review or held, as `ClassroomUsageParser.bookingMarks` has them.
BOOKING_MARKS = ("借用", "預約", "申請", "審核", "核准", "保留")

logger = logging.getLogger(__name__)


# ---------------- pure helpers ----------------

def day_argument(when: date) -> str:
    """ASP.NET Calendar postback argument: days since 2000-01-01, in UTC."""
    utc = datetime(when.year, when.month, when.day, tzinfo=UTC)
    return str((utc - CALENDAR_EPOCH).days)


def is_query_page(html: str) -> bool:
    return CAMPUS_SELECT in html


def form_fields(html: str) -> dict[str, str]:
    """Everything the form would submit, __VIEWSTATE and friends included."""
    soup = BeautifulSoup(html, "html.parser")
    form = soup.find("form")
    fields: dict[str, str] = {}
    if not form:
        return fields

    for inp in form.find_all("input"):
        name = inp.get("name")
        if not name:
            continue
        kind = (inp.get("type") or "text").lower()
        if kind in ("submit", "button", "image"):
            continue
        # Unchecked boxes are not submitted by a browser either.
        if kind in ("checkbox", "radio") and not inp.has_attr("checked"):
            continue
        fields[name] = inp.get("value", "")

    for select in form.find_all("select"):
        name = select.get("name")
        if not name:
            continue
        options = select.find_all("option")
        chosen = next(
            (o for o in options if o.has_attr("selected")),
            options[0] if options else None,
        )
        fields[name] = chosen.get("value", "") if chosen else ""
    return fields


def parse_options(html: str, name: str) -> list[dict[str, str]]:
    """Dropdown options, minus the empty-valued "please choose" entry."""
    soup = BeautifulSoup(html, "html.parser")
    select = soup.find("select", attrs={"name": name})
    if not select:
        return []
    out = []
    for option in select.find_all("option"):
        code = option.get("value", "")
        if not code:
            continue
        out.append({"code": code, "name": option.get_text(strip=True)})
    return out


def _direct_rows(table) -> list:
    """Direct <tr> children, stepping through the tbody the parser inserts.

    Not `table.find_all("tr")`: each cell holds a nested table whose rows
    would come along for the ride.
    """
    rows = []
    for child in table.find_all(recursive=False):
        if child.name == "tr":
            rows.append(child)
        elif child.name in ("tbody", "thead", "tfoot"):
            rows.extend(c for c in child.find_all(recursive=False) if c.name == "tr")
    return rows


def _parse_slot(cell) -> dict[str, Any]:
    """One slot as the app reads it (`ClassroomUsageParser.slotUse`): free, booked or a course.

    The lines are split at `<br>` and read through every element but the
    nested placeholder table every cell holds. A booking reads
    `<booker></br> 已借用`: it is told by that marker line, not by the cell
    colour, which lands on the wrong cells of a second page. The booker is a
    person, so a booked slot carries no text.
    """
    parts = [""]

    def read(node) -> None:
        for child in node.children:
            if isinstance(child, Comment):
                continue
            if isinstance(child, NavigableString):
                parts[-1] += str(child)
            elif child.name == "br":
                parts.append("")
            elif child.name != "table":
                read(child)

    read(cell)
    lines = [line for line in (re.sub(r"\s+", " ", p).strip() for p in parts) if line]
    if not lines:
        return {"use": "free"}
    if any(mark in line for line in lines for mark in BOOKING_MARKS):
        return {"use": "booked"}
    return {"use": "course", "name": lines[0], "teacher": " ".join(lines[1:])}


def parse_grid(html: str) -> list[dict[str, Any]] | None:
    """Room rows, or None when the grid is absent (see module docstring)."""
    # html.parser drops an end tag with no start tag; HTML5 reads `</br>` as `<br>`.
    soup = BeautifulSoup(STRAY_BR.sub("<br>", html), "html.parser")
    grid = soup.find(id=GRID_ID)
    if grid is None:
        return None
    rows = _direct_rows(grid)
    if not rows:
        return None

    out = []
    # First row is the header, last is the pager; rooms are in between.
    for row in rows[1:]:
        cells = [c for c in row.find_all(recursive=False) if c.name == "td"]
        # The pager row is a single colspan cell, so a column-count mismatch
        # means this is not a data row.
        if len(cells) != SECTION_COUNT + 1:
            continue
        name = cells[0].get_text(strip=True)
        if not name:
            continue
        out.append({
            "name": name,
            "slots": [_parse_slot(c) for c in cells[1:]],
        })
    return out


def parse_pager_target(html: str, page: int) -> tuple[str, str] | None:
    """Postback target for `page`, read from the pager — never hardcoded."""
    soup = BeautifulSoup(html, "html.parser")
    grid = soup.find(id=GRID_ID)
    if grid is None:
        return None
    rows = _direct_rows(grid)
    if not rows:
        return None
    for link in rows[-1].find_all("a"):
        if link.get_text(strip=True) != str(page):
            continue
        m = DO_POSTBACK.search(link.get("href", ""))
        if m:
            return m.group(1), m.group(2)
    return None


def find_form_post_bridge(html: str) -> tuple[str, dict[str, str]] | None:
    """The OIDC response_mode=form_post page, or None if this is not one."""
    soup = BeautifulSoup(html, "html.parser")
    for form in soup.find_all("form"):
        action = (form.get("action") or "").strip()
        if not action:
            continue
        fields = {
            i.get("name"): i.get("value", "")
            for i in form.find_all("input") if i.get("name")
        }
        # Only an authorization code counts; the login page also has an action
        # and plenty of inputs.
        if "code" in fields or "id_token" in fields:
            return action, fields
    return None


# ---------------- client ----------------

class ClassroomClient:
    def __init__(self, bridge: NtustSsoBridge) -> None:
        self._http = bridge.client
        self._campus_page: dict[str, str] = {}

    def open_query_page(self) -> str | None:
        """Complete the handshake and return the query page, or None."""
        resp = self._http.get(QUERY_URL)
        if is_query_page(resp.text):
            return resp.text

        bridge = find_form_post_bridge(resp.text)
        if bridge is None:
            logger.info("No authorization-code form; the SSO session expired.")
            return None
        action, fields = bridge
        # ssoam2 writes the bridge form's action as a site-relative path
        # ("/signin-oidc"). The client carries no base_url, so posting it raw
        # raises httpx.UnsupportedProtocol and the handshake dies one hop from
        # the end. Same resolution the SSO bridge itself uses.
        posted = self._http.post(
            urljoin(str(resp.url), action), data=fields,
            headers={"Referer": QUERY_URL},
        )
        if is_query_page(posted.text):
            return posted.text
        # signin-oidc's 302 usually lands back on the page that started the
        # handshake; ask once more if it did not.
        again = self._http.get(QUERY_URL)
        return again.text if is_query_page(again.text) else None

    def _postback(
        self,
        html: str,
        target: str,
        argument: str = "",
        values: dict[str, str] | None = None,
    ) -> str:
        fields = form_fields(html)
        fields.update(values or {})
        fields["__EVENTTARGET"] = target
        fields["__EVENTARGUMENT"] = argument
        resp = self._http.post(
            QUERY_URL, data=fields, headers={"Referer": QUERY_URL},
        )
        # A 500 here is the __EVENTVALIDATION failure described above; it is
        # returned as a readable page, so do not raise on it.
        if resp.status_code >= 500:
            logger.warning("cour01 answered %s — postback order wrong?", resp.status_code)
        return resp.text

    def campuses(self) -> list[dict[str, Any]] | None:
        """Campuses and their buildings — one postback per campus."""
        page = self.open_query_page()
        if page is None:
            return None
        out = []
        for campus in parse_options(page, CAMPUS_SELECT):
            selected = self._postback(
                page, CAMPUS_SELECT, values={CAMPUS_SELECT: campus["code"]},
            )
            if not is_query_page(selected):
                logger.error("Campus %s did not return the query page", campus["code"])
                return None
            self._campus_page[campus["code"]] = selected
            out.append({
                **campus,
                "buildings": parse_options(selected, BUILDING_SELECT),
            })
        return out or None

    def usage(
        self,
        campus_code: str,
        when: date,
        building_code: str | None = None,
    ) -> dict[str, Any] | None:
        result = self._fetch_usage(campus_code, when, building_code)
        if result is not None:
            return result
        # The cached ViewState may have gone stale; drop it and retry once.
        if self._campus_page.pop(campus_code, None) is None:
            return None
        logger.info("ViewState stale, redoing the handshake")
        return self._fetch_usage(campus_code, when, building_code)

    def _fetch_usage(
        self,
        campus_code: str,
        when: date,
        building_code: str | None,
    ) -> dict[str, Any] | None:
        page = self._campus_page.get(campus_code)
        if page is None:
            opened = self.open_query_page()
            if opened is None:
                return None
            page = opened
            if building_code:
                page = self._postback(
                    opened, CAMPUS_SELECT, values={CAMPUS_SELECT: campus_code},
                )
                if not is_query_page(page):
                    return None
                self._campus_page[campus_code] = page

        # Calendar, campus and building go out together: the calendar is the
        # event, the other two ride along as form values.
        values = {CAMPUS_SELECT: campus_code}
        if building_code:
            values[BUILDING_SELECT] = building_code
        html = self._postback(
            page, CALENDAR_ID, argument=day_argument(when), values=values,
        )

        rooms: list[dict[str, Any]] = []
        for page_index in range(1, MAX_PAGES + 1):
            parsed = parse_grid(html)
            if parsed is None:
                return None
            rooms.extend(parsed)
            nxt = parse_pager_target(html, page_index + 1)
            if nxt is None:
                break
            html = self._postback(html, nxt[0], argument=nxt[1])

        return {
            "campus": campus_code,
            "building": building_code,
            "date": when.isoformat(),
            "sections": SECTION_COUNT,
            "rooms": rooms,
        }


def main() -> int:
    logging.basicConfig(level=logging.INFO, format="%(levelname)s - %(message)s")
    # INFO logs from httpx/httpcore include full request URLs, which can carry auth tokens.
    logging.getLogger("httpx").setLevel(logging.WARNING)
    logging.getLogger("httpcore").setLevel(logging.WARNING)
    try:
        sid, pwd = load_creds()
    except RuntimeError as e:
        print(e, file=sys.stderr)
        return 2

    argv = sys.argv[1:]
    campus = argv[0] if argv else None
    building = argv[1] if len(argv) > 1 else None
    # Local date on purpose: the caller is asking about rooms on the campus
    # they are standing on, so the machine's own day is the right default.
    when = date.fromisoformat(argv[2]) if len(argv) > 2 else date.today()  # noqa: DTZ011

    with NtustSsoBridge(sid, pwd) as bridge:
        if not bridge.ensure_service_login(QUERY_URL):
            print("[FAIL] NTUST SSO login failed", file=sys.stderr)
            return 3
        client = ClassroomClient(bridge)

        if campus is None:
            campuses = client.campuses()
            if campuses is None:
                print("[FAIL] could not read campus list", file=sys.stderr)
                return 3
            print(json.dumps(campuses, ensure_ascii=False, indent=2))
            return 0

        usage = client.usage(campus, when, building)
        if usage is None:
            print("[FAIL] could not read the grid", file=sys.stderr)
            return 3
        print(json.dumps(usage, ensure_ascii=False))
    return 0


def _self_check() -> None:
    """Parsers are pure; exercise the shapes that actually differ."""
    assert day_argument(date(2000, 1, 1)) == "0"
    assert day_argument(date(2000, 1, 2)) == "1"
    assert day_argument(date(2026, 9, 15)) == str((datetime(2026, 9, 15, tzinfo=UTC) - CALENDAR_EPOCH).days)

    # No grid at all -> None (failure), distinct from a grid with no rows.
    assert parse_grid("<html><body>login please</body></html>") is None

    cells = "".join(f"<td>c{i}</td>" for i in range(SECTION_COUNT))
    header = "<tr><th>room</th></tr>"
    row = f'<tr><td>T1-101</td>{cells}</tr>'
    pager = "<tr><td colspan='15'><a href=\"javascript:__doPostBack('showinfo_grd$_ctl54$_ctl1','')\">2</a></td></tr>"
    html = f"<table id='{GRID_ID}'>{header}{row}{pager}</table>"
    grid = parse_grid(html)
    assert grid is not None and len(grid) == 1, grid
    assert grid[0]["name"] == "T1-101"
    assert len(grid[0]["slots"]) == SECTION_COUNT

    # Weekend shape: grid present, no data rows -> [] not None.
    empty = parse_grid(f"<table id='{GRID_ID}'>{header}{pager}</table>")
    assert empty == [], empty

    # The pager target must be read, not assumed.
    assert parse_pager_target(html, 2) == ("showinfo_grd$_ctl54$_ctl1", "")
    assert parse_pager_target(html, 3) is None

    # Course and teacher sit on either side of the site's stray </br>, and the
    # nested placeholder must not leak into either.
    placeholder = "<table style='height:16px;width:80px'><tr><td></td></tr></table>"
    slots = [
        f"<td>{placeholder}\n\t\t微積分<!-- x --></br>王小明\n\t</td>",
        f"<td>{placeholder}</br></td>",
        f"<td style='background-color:YellowGreen'>{placeholder}王小明</br> 已借用</td>",
        "<td style='background-color:YellowGreen'>"
        "<table><tr><td bgcolor='#ff0'>1</td></tr></table></td>",
        f"<td>{placeholder}王小明</br>已預約</td>",
    ]
    slots += [f"<td>{placeholder}</br></td>"] * (SECTION_COUNT - len(slots))
    split = parse_grid(
        f"<table id='{GRID_ID}'>{header}<tr><td>T1-101</td>{''.join(slots)}</tr>{pager}</table>"
    )
    assert split is not None and len(split) == 1, split
    got = split[0]["slots"]
    assert got[0] == {"use": "course", "name": "微積分", "teacher": "王小明"}, got[0]
    # A slot with only the placeholder and the stray tag is free, not missing.
    assert got[1] == {"use": "free"}, got[1]
    # A booking is told by its marker line, and the booker's name is never kept.
    assert got[2] == {"use": "booked"}, got[2]
    # Colour alone is not a booking (it lands on the wrong cells of page two),
    # and a nested table's text is not the slot's.
    assert got[3] == {"use": "free"}, got[3]
    assert got[4] == {"use": "booked"}, got[4]

    # The login page is not an OIDC bridge.
    assert find_form_post_bridge(
        "<form action='/x'><input name='Username'><input name='Password'></form>"
    ) is None
    assert find_form_post_bridge(
        "<form action='/signin-oidc'><input name='code' value='C'>"
        "<input name='state' value='S'></form>"
    ) == ("/signin-oidc", {"code": "C", "state": "S"})

    # A site-relative bridge action has to resolve against the page it came
    # from; posting "/signin-oidc" as-is is not a URL httpx will accept.
    assert urljoin(
        "https://cour01.ntust.edu.tw/classroom_usecondition.aspx", "/signin-oidc"
    ) == "https://cour01.ntust.edu.tw/signin-oidc"

    # Unchecked boxes and submit buttons stay out of the payload.
    fields = form_fields(
        "<form><input name='__VIEWSTATE' value='V'>"
        "<input type='submit' name='btn' value='go'>"
        "<input type='checkbox' name='cb' value='1'>"
        "<select name='s'><option value='a'>A</option>"
        "<option value='b' selected>B</option></select></form>"
    )
    assert fields == {"__VIEWSTATE": "V", "s": "b"}, fields
    print("self-check OK")


if __name__ == "__main__":
    if "--self-check" in sys.argv:
        _self_check()
        sys.exit(0)
    sys.exit(main())
