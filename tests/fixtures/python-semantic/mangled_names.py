_Holder__shared = 1


class Holder:
    __field = 2
    other = _Holder__field

    def read(self):
        return __shared

    def write(self):
        __local = 3
        return _Holder__missing
