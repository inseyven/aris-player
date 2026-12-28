// Copyright © 2026 Seyven. SPDX-License-Identifier: GPL-3.0-or-later
// prints UserChoice::hash() of every input line (compare with sfta.py)
#include "../../src/userchoicehash.h"
#include <QTextStream>
int main()
{
    QTextStream in(stdin), out(stdout);
    QString line;
    while (in.readLineInto(&line))
        out << UserChoice::hash(line) << '\n';
}
