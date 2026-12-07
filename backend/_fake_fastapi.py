"""시험용: FastAPI 가 없는 컴퓨터에서도 main.py 주소 함수를 직접 부를 수 있게 흉내 냄."""
import sys
import types

try:
    import fastapi  # noqa: F401
except ImportError:  # ---------- FastAPI 흉내 (이 시험에서만) ----------
    class HTTPException(Exception):
        def __init__(self, status_code, detail=None):
            super().__init__(detail)
            self.status_code, self.detail = status_code, detail

    class _App:
        def __init__(self, *a, **k):
            pass

        def _deco(self, *a, **k):
            return lambda f: f

        get = post = put = delete = middleware = _deco

        def include_router(self, *a, **k):
            pass

        add_middleware = mount = include_router

    fa = types.ModuleType("fastapi")
    fa.FastAPI, fa.APIRouter, fa.HTTPException = _App, _App, HTTPException
    fa.Depends = lambda *a, **k: None
    fa.File = fa.Form = lambda *a, **k: None
    fa.UploadFile = object
    sec = types.ModuleType("fastapi.security")
    sec.HTTPBearer = lambda *a, **k: None
    sec.HTTPAuthorizationCredentials = object
    cors = types.ModuleType("fastapi.middleware.cors")
    cors.CORSMiddleware = object
    st = types.ModuleType("fastapi.staticfiles")
    st.StaticFiles = lambda *a, **k: None
    resp = types.ModuleType("fastapi.responses")
    resp.FileResponse = lambda path, *a, **k: {"file": str(path)}
    resp.Response = lambda content=b"", media_type=None, headers=None, **k: {"content": content, "media_type": media_type}
    sys.modules.update({"fastapi": fa, "fastapi.security": sec, "fastapi.middleware": types.ModuleType("m"),
                        "fastapi.middleware.cors": cors, "fastapi.staticfiles": st,
                        "fastapi.responses": resp})

