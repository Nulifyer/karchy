#include <QtWidgets>
#include <cstdio>
static void L(const char*t){printf("HIT %s\n",t);fflush(stdout);}
int main(int c,char**v){QApplication a(c,v);QWidget w;w.setWindowTitle("Probe");w.resize(700,450);auto*l=new QVBoxLayout(&w);
auto*k=new QPushButton("Press main");QObject::connect(k,&QPushButton::clicked,[]{L("main");});l->addWidget(k);
auto*o=new QPushButton("Open dialog");QObject::connect(o,&QPushButton::clicked,[&]{auto*d=new QDialog(&w);d->setWindowTitle("Probe dialog");d->resize(360,160);auto*dl=new QVBoxLayout(d);auto*x=new QPushButton("Confirm here");QObject::connect(x,&QPushButton::clicked,[d]{L("dialog");d->close();});dl->addWidget(x);d->open();});l->addWidget(o);
auto*m=new QPushButton("Choices");auto*mn=new QMenu(m);mn->addAction("First item");QObject::connect(mn->addAction("Second item"),&QAction::triggered,[]{L("menu");});mn->addAction("Third item");m->setMenu(mn);l->addWidget(m);
auto*e=new QLineEdit;e->setPlaceholderText("Name field");e->setAccessibleName("Name field");QObject::connect(e,&QLineEdit::textChanged,[]{L("text");});l->addWidget(e);l->addStretch();w.show();return a.exec();}
