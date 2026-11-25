"""처음 한 번만: 승인된 운영자 계정 만들기.

운영자는 다른 사람의 가입을 승인하는 사람이라 앱에서 스스로 가입할 수 없다.
첫 운영자는 이 파일로 만들고, 그 뒤 기사·운영자는 앱에서 초대 코드로 가입한다.

실행 (backend 폴더에서):  py -3.12 create_operator.py
"""
import getpass

import auth

print("첫 운영자 계정 만들기")
name = input("이름: ").strip()
while True:
    phone = input("휴대폰 번호 (로그인 아이디, 숫자만 예: 01012345678): ").strip()
    if phone.isdigit() and len(phone) in (10, 11):
        break
    print("  - 없이 숫자 10~11자리로 다시 입력해 주세요")
while True:
    birth = input("생년월일 (8자리 숫자, 예: 19900131): ").strip()
    if birth.isdigit() and len(birth) == 8:
        break
    print("  - 없이 숫자 8자리로 다시 입력해 주세요")
org = input("소속 기관 (예: 원주시 노인복지관): ").strip() or "한걸음 운영"
pw = getpass.getpass("비밀번호 (8자 이상, 입력해도 화면에 안 보여요): ")

try:
    user = auth.create_first_operator(name, phone, pw, birth, org)
    print(f"\n완료 ✅  {user['name']} ({user['phone']}) 운영자 계정이 만들어졌어요.")
except auth.AuthError as e:
    print(f"\n실패: {e.message}")
