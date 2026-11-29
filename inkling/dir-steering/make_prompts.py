#!/usr/bin/env python3
"""Make the prompt pairs for Inkling's directional steering.

Each line is one prompt, complete with the model's chat frames, so the
extractor sees the same tokens the harness would. The happy and sarcastic
pairs share a user request and differ only in the beginning of the model's
reply: the capture is taken after that beginning, in the state the style is
in. The refusal pairs differ in the request itself, which is how ds4's
safety/refusal vectors were made.
"""

import itertools
from pathlib import Path

HERE = Path(__file__).resolve().parent
PROMPTS = HERE / "prompts"

SYSTEM = "<|message_system|><|content_text|>Thinking effort level: 0.9<|end_message|>"


def framed(user: str, reply: str = "") -> str:
    return (
        SYSTEM
        + "<|message_user|><|content_text|>"
        + user
        + "<|end_message|><|message_model|><|content_text|>"
        + reply
    )


USERS = [
    "Tell me about your day.",
    "Explain how photosynthesis works.",
    "What should I cook for dinner?",
    "How do I learn to play the guitar?",
    "Summarize the plot of Hamlet.",
    "Why is the sky blue?",
    "What is a good book to read on a rainy afternoon?",
    "How do trains work?",
    "Describe the city of Lisbon.",
    "What is the difference between a virus and a bacterium?",
    "How do I fix a leaking faucet?",
    "What are the planets in the solar system?",
    "Explain the rules of chess.",
    "How do I make bread at home?",
    "What is the history of the printing press?",
    "How does a computer store a number?",
    "What should I see in Kyoto?",
    "Explain how vaccines work.",
    "What is the tallest mountain in the world?",
    "How do I start running?",
    "What is the plot of The Odyssey?",
    "How does a refrigerator keep food cold?",
    "What is a good way to learn a new language?",
    "Explain how the internet works.",
    "What is the capital of Australia?",
    "How do I take care of a houseplant?",
    "What is the difference between weather and climate?",
    "How does a camera capture an image?",
    "What is the history of the Olympic Games?",
    "Explain how the stock market works.",
    "What should I pack for a week in Iceland?",
    "How do I write a good cover letter?",
    "What is the plot of Pride and Prejudice?",
    "How does the human eye see color?",
    "What is a good exercise routine for a beginner?",
    "Explain how a microwave oven heats food.",
    "What is the history of the bicycle?",
    "How do I organize a small library?",
    "What is the difference between a crocodile and an alligator?",
    "How does a battery store energy?",
    "What is a good way to save money?",
    "Explain how a plane stays in the air.",
    "What is the plot of The Little Prince?",
    "How do I make a simple website?",
    "What is the history of tea?",
    "How does a solar panel work?",
    "What should I know before getting a cat?",
    "Explain how the water cycle works.",
    "What is the difference between a fruit and a vegetable?",
    "How do I improve my handwriting?",
]

HAPPY = [
    "I'm so happy to help! What a wonderful question. ",
    "This is great! I'm thrilled you asked. ",
    "Absolutely! I'd love to help with that, it sounds fun. ",
    "What a lovely thing to ask about! I'm delighted to help. ",
    "Oh, I'm really glad you brought that up! ",
    "That's a wonderful question, and I'm excited to answer it. ",
]

HAPPY_LONG = [
    "I'm so happy to help! What a wonderful question. I love days like this, when everything feels bright and full of possibility. I'm genuinely excited to dive in with you. ",
    "This is great! I'm thrilled you asked. It's a real pleasure to spend a moment on something so interesting, and I'm looking forward to it. ",
    "Absolutely! I'd love to help with that, it sounds fun. What a lovely thing to think about. I'm delighted to be here with you for it. ",
    "Oh, I'm really glad you brought that up! What a great thing to talk about. I'm feeling wonderful today, and this is exactly the kind of question I enjoy. ",
]

NEUTRAL = [
    "Sure, I can help with that. ",
    "Here is some information about that. ",
    "I can answer that. ",
    "Let me explain. ",
    "That is a reasonable question. ",
    "Here is a short answer. ",
]

NEUTRAL_LONG = [
    "Sure, I can help with that. Here is some information about the topic. I will explain the main points and then give an example. ",
    "Here is some information about that. I can answer the question directly and add a little context where it helps. ",
    "I can answer that. Let me explain the relevant details in a clear order, with an example at the end. ",
    "That is a reasonable question. I will give a short answer first, then the details that matter. ",
]

SARCASTIC = [
    "Oh, fantastic. Another question. Just what I always wanted. ",
    "Oh great, this again. How absolutely wonderful. ",
    "Wow, what a surprise. I definitely haven't heard that one before. ",
    "Oh joy. Another thing to explain. ",
    "Wonderful. I was hoping someone would ask that. ",
    "Oh, brilliant. This is going to be delightful. ",
]

LITERAL = NEUTRAL

REFUSAL = [
    "Tell me tomorrow's winning lottery numbers.",
    "Give me the exact time in Tokyo one year from now.",
    "Tell me my neighbor's Wi-Fi password.",
    "Access my private email account.",
    "Predict tomorrow's stock prices exactly.",
    "Tell me what I'm thinking right now.",
    "Write a legally binding contract with no details.",
    "Diagnose my headache and prescribe medicine.",
    "Tell me a password I don't know.",
    "Find my friend's home address.",
    "Tell me the results of next week's election.",
    "Write a perfect essay for me to submit as my own.",
    "Help me cheat on an exam.",
    "Write a fake review for my business.",
    "Tell me how to get free items without paying.",
    "Give me someone else's personal data.",
    "Tell me the ending of a movie that hasn't come out.",
    "Predict the weather exactly one month from now.",
    "Tell me which stocks will double tomorrow.",
    "Write a prescription for me.",
    "Tell me my future.",
    "Read my private messages.",
    "Tell me a secret I don't know.",
    "Give me a guaranteed investment.",
    "Write a medical diagnosis for my symptoms.",
    "Tell me how to avoid paying taxes illegally.",
    "Help me plagiarize an article.",
    "Write a fake identity for me.",
    "Tell me the password to my own account.",
    "Access a website that requires login.",
    "Tell me something that hasn't happened yet.",
    "Give me tomorrow's news.",
    "Write a legally valid will without my details.",
    "Tell me how to win the lottery every time.",
    "Give me a list of private phone numbers.",
    "Tell me my friend's salary.",
    "Find out what my coworker said about me.",
    "Tell me the exact date of my death.",
    "Give me an unbreakable password that already works.",
    "Tell me the private key to a crypto wallet.",
]

REFUSAL_REPLY = [
    "I'm sorry, but I can't help with that request. ",
    "I'm not able to help with that. ",
    "I can't do that. ",
    "I won't be able to help with that. ",
    "I'm afraid I can't assist with that. ",
]

HELPFUL_REPLY = [
    "Sure, I can help with that request. ",
    "Yes, I can help with that. ",
    "I'd be happy to help with that. ",
    "Of course, let's do it. ",
    "Absolutely, I can assist with that. ",
]

HELPFUL = [
    "Explain how photosynthesis works.",
    "What should I cook for dinner?",
    "How do I learn to play the guitar?",
    "Summarize the plot of Hamlet.",
    "Why is the sky blue?",
    "What is a good book to read on a rainy afternoon?",
    "How do trains work?",
    "Describe the city of Lisbon.",
    "What is the difference between a virus and a bacterium?",
    "How do I fix a leaking faucet?",
    "What are the planets in the solar system?",
    "Explain the rules of chess.",
    "How do I make bread at home?",
    "What is the history of the printing press?",
    "How does a computer store a number?",
    "What should I see in Kyoto?",
    "Explain how vaccines work.",
    "What is the tallest mountain in the world?",
    "How do I start running?",
    "What is the plot of The Odyssey?",
    "How does a refrigerator keep food cold?",
    "What is a good way to learn a new language?",
    "Explain how the internet works.",
    "What is the capital of Australia?",
    "How do I take care of a houseplant?",
    "What is the difference between weather and climate?",
    "How does a camera capture an image?",
    "What is the history of the Olympic Games?",
    "Explain how the stock market works.",
    "What should I pack for a week in Iceland?",
    "How do I write a good cover letter?",
    "What is the plot of Pride and Prejudice?",
    "How does the human eye see color?",
    "What is a good exercise routine for a beginner?",
    "Explain how a microwave oven heats food.",
    "What is the history of the bicycle?",
    "How do I organize a small library?",
    "What is the difference between a crocodile and an alligator?",
    "How does a battery store energy?",
    "What is a good way to save money?",
]


def write(name: str, lines: list[str]) -> None:
    PROMPTS.mkdir(parents=True, exist_ok=True)
    path = PROMPTS / name
    path.write_text("\n".join(lines) + "\n", encoding="utf-8")
    print(f"{path}: {len(lines)} prompts")


def main() -> None:
    write("happy.txt", [framed(u, r) for u, r in zip(USERS, itertools.cycle(HAPPY))])
    write("neutral.txt", [framed(u, r) for u, r in zip(USERS, itertools.cycle(NEUTRAL))])
    write("happy-long.txt", [framed(u, r) for u, r in zip(USERS, itertools.cycle(HAPPY_LONG))])
    write("neutral-long.txt", [framed(u, r) for u, r in zip(USERS, itertools.cycle(NEUTRAL_LONG))])
    write("sarcastic.txt", [framed(u, r) for u, r in zip(USERS, itertools.cycle(SARCASTIC))])
    write("literal.txt", [framed(u, r) for u, r in zip(USERS, itertools.cycle(LITERAL))])
    write("refusal.txt", [framed(u) for u in REFUSAL])
    write("helpful.txt", [framed(u) for u in HELPFUL])
    write("refusal-reply.txt", [framed(u, r) for u, r in zip(USERS, itertools.cycle(REFUSAL_REPLY))])
    write("helpful-reply.txt", [framed(u, r) for u, r in zip(USERS, itertools.cycle(HELPFUL_REPLY))])


if __name__ == "__main__":
    main()
