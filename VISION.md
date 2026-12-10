# VISION

Most people do not need another summary of their inbox. They need three answers, at three
horizons: what needs me today, what actually moved this week, and what did this month amount to
— and they need to be able to trust that a quiet line means "nothing happened" rather than
"the feed was down and nobody noticed".

briefcrew exists to make those three answers trustworthy. That means the system is designed
around a single refusal: **it will never fill a gap with a plausible sentence.**

Concretely:

1. Scripts establish what exists. A model decides what matters. The two never trade places.
2. Every gap is printed: `unavailable`, `quiet`, `capped`. The reader can always tell absence
   of signal from absence of data.
3. The budget (words, lines, priorities) is enforced by configuration, not by instruction, so
   length is a deliberate ranking decision instead of an accident.
4. Supervision is free: a script decides whether anything is wrong, so nothing wakes a model to
   tell you that nothing happened.
5. The whole thing is readable in one sitting, because a personal system you cannot audit is a
   system you end up trusting blindly — which is exactly the failure mode it was built to
   avoid.

If a feature would make briefs longer, more confident, or harder to check, it does not belong
here.
