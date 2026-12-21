import sys
print(sys.implementation.name, sys.platform)
squares = [n * n for n in range(1, 6)]
print(squares)
print('sum =', sum(squares))
