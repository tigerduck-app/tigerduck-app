"""The signed-in student's department, double majors and minors, from the double
major and minor system on cour01.ntust.edu.tw (`StudentDoubleMajor`).

`Announcement/Index` is public and names nobody. Signed in, its script fills it
from two JSON endpoints:

- `POST Announcement/QueryStudentInfo`: the student. `Department` is the name
  the course query lists the department under (`departments?collegeNo=`), so it
  maps to the two-letter course code. It stays Chinese after `Home/SetCulture`.
- `GET QueryStudyStatus/GetDoubleAndAssist`: the double majors (`serverModelA`)
  and minors (`serverModelB`), each row naming its `ApplyDepartment`.

Every value in both answers is JSON in a string, decoded a second time, and
`serverMessage` is empty unless the request failed.

- Signed out, both endpoints answer 302 to ssoam2. Opening the site's root signs
  in.
- The page says the system lets in only second to fourth year students and the
  last year of the two-year program. What it answers anyone else was not seen.
- Seen with one account that has neither, so the rows of a double major and of a
  minor are known only from the page's script, which shows `ApplyDepartment`.

`python -m api.ntust.student_departments` prints the departments alone;
`--self-check` reads the samples below and sends nothing.
"""

from __future__ import annotations

import json
import sys
from typing import Any

from api import load_creds
from api.ntust.sso import NtustSsoBridge

ROOT_URL = "https://cour01.ntust.edu.tw/StudentDoubleMajor/"


def decoded(answer: dict[str, str], field: str) -> Any:
    """`field` of an answer, or ValueError with the school's message."""
    message = json.loads(answer["serverMessage"])
    if message:
        raise ValueError(message)
    return json.loads(answer[field])


def major(answer: dict[str, str]) -> str | None:
    name = (decoded(answer, "serverModel").get("Department") or "").strip()
    return name or None


def applied(answer: dict[str, str], field: str) -> list[str]:
    names = ((row.get("ApplyDepartment") or "").strip() for row in decoded(answer, field))
    return [name for name in names if name]


def departments(info: dict[str, str], status: dict[str, str]) -> dict[str, Any]:
    return {
        "major": major(info),
        "double_majors": applied(status, "serverModelA"),
        "minors": applied(status, "serverModelB"),
    }


def fetch(bridge: NtustSsoBridge) -> dict[str, Any]:
    http = bridge.client
    info = http.post(ROOT_URL + "Announcement/QueryStudentInfo", json={})
    status = http.get(ROOT_URL + "QueryStudyStatus/GetDoubleAndAssist")
    for answer in (info, status):
        answer.raise_for_status()
        if "json" not in answer.headers.get("content-type", ""):
            raise RuntimeError("The SSO session did not reach the system.")
    return departments(info.json(), status.json())


def _self_check() -> None:
    info = {
        "serverModel": json.dumps({"StuName": "王大明", "StudentId": "B11300000", "Department": "資訊工程系 "}),
        "serverMessage": '""',
    }
    status = {
        "serverModelA": json.dumps([{"ApplyDepartment": "企業管理系"}]),
        "serverModelB": json.dumps([{"ApplyDepartment": "應用外語系"}, {"ApplyDepartment": None}]),
        "serverMessage": '""',
    }
    assert departments(info, status) == {
        "major": "資訊工程系", "double_majors": ["企業管理系"], "minors": ["應用外語系"],
    }
    assert departments(info, status | {"serverModelA": "[]", "serverModelB": "[]"})["double_majors"] == []
    assert major({"serverModel": '{"Department": null}', "serverMessage": '""'}) is None
    try:
        major({"serverModel": "null", "serverMessage": '"系統發生錯誤"'})
    except ValueError as refusal:
        assert str(refusal) == "系統發生錯誤"
    else:
        raise AssertionError("a refusal was read as an answer")
    print("ok")


def main() -> None:
    if "--self-check" in sys.argv[1:]:
        _self_check()
        return
    student_id, password = load_creds()[:2]
    with NtustSsoBridge(student_id, password) as bridge:
        if not bridge.ensure_service_login(ROOT_URL):
            raise SystemExit("Sign-in failed.")
        print(json.dumps(fetch(bridge), ensure_ascii=False, indent=2))


if __name__ == "__main__":
    main()
