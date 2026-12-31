import {
  afterNextRender,
  ChangeDetectionStrategy,
  Component,
  DestroyRef,
  ElementRef,
  inject,
} from '@angular/core';
import { TranslatePipe } from '@ngx-translate/core';
import { LanguageService } from '../../core/language.service';

interface PortfolioDescription {
  readonly de: string;
  readonly en: string;
}

interface PortfolioProject {
  readonly id: string;
  readonly title: string;
  readonly imageSrc: string;
  readonly completionDate: string;
  readonly technologies: readonly string[];
  readonly description: PortfolioDescription;
  readonly githubUrl: string;
  readonly liveUrl: string;
  readonly showLiveTest: boolean;
}

@Component({
  selector: 'app-portfolio',
  imports: [TranslatePipe],
  templateUrl: './portfolio.html',
  styleUrl: './portfolio.scss',
  changeDetection: ChangeDetectionStrategy.OnPush,
})
export class Portfolio {
  private readonly languageService = inject(LanguageService);

  protected readonly language = this.languageService.language;
  private readonly element = inject(ElementRef<HTMLElement>);
  private readonly destroyRef = inject(DestroyRef);

  constructor() {
    afterNextRender(() => {
      if (
        !('IntersectionObserver' in window) ||
        window.matchMedia('(prefers-reduced-motion: reduce)').matches
      ) {
        return;
      }

      const host = this.element.nativeElement as HTMLElement;
      const cards = host.querySelectorAll<HTMLElement>('.portfolio__project');

      const observer = new IntersectionObserver(
        (entries) => {
          for (const entry of entries) {
            if (entry.isIntersecting) {
              entry.target.classList.add('portfolio__project--visible');
              observer.unobserve(entry.target);
            }
          }
        },
        { threshold: 0.1 },
      );

      for (const card of cards) {
        card.classList.add('portfolio__project--motion-ready');
        observer.observe(card);
      }

      this.destroyRef.onDestroy(() => observer.disconnect());
    });
  }

  protected readonly projects: readonly PortfolioProject[] = [
    {
      id: 'pokedex',
      title: 'Pokédex',
      imageSrc: '/img/projects/pokedex.png',
      completionDate: '10/26',
      technologies: ['JavaScript', 'HTML', 'CSS', 'Api'],
      description: {
        de: 'Basierend auf der PokéAPI – einer einfachen Bibliothek, die Pokémon-Informationen bereitstellt und katalogisiert.',
        en: 'Based on the PokéAPI a simple library that provides and catalogues pokemon information.',
      },
      githubUrl: 'https://github.com/SelOz34/PokeDex',
      liveUrl: 'https://selimoezbek.developerakademie.net/PokeDex/index.html',
      showLiveTest: true,
    },
    {
      id: 'pollo-loco',
      title: 'Pollo Loco',
      imageSrc: '/img/projects/pollo-loco.png',
      completionDate: '11/26',
      technologies: ['JavaScript', 'HTML', 'CSS'],
      description: {
        de: 'Ein objektorientiertes Spiel zum Springen, Laufen und Werfen. Hilf Pepe dabei, Münzen und Tabasco-Salsa zu finden, um gegen das verrückte Huhn zu kämpfen.',
        en: 'Jump, run and throw game based on object-oriented approach. Help Pepe to find coins and tabasco salsa to fight against the crazy hen.',
      },
      githubUrl: 'https://github.com/SelOz34/Polo-Loco',
      liveUrl: 'https://selimoezbek.developerakademie.net/PoloLoco/index.html',
      showLiveTest: true,
    },
    {
      id: 'join',
      title: 'Join',
      imageSrc: '/img/projects/join.png',
      completionDate: '12/26',
      technologies: ['Angular', 'TypeScript', 'HTML', 'CSS', 'Supabase'],
      description: {
        de: 'Ein vom Kanban-System inspirierter Aufgabenmanager. Erstelle und organisiere Aufgaben per Drag-and-drop und weise Benutzer sowie Kategorien zu.',
        en: 'Task manager inspired by the Kanban System. Create and organize tasks using drag and drop functions, assign users and categories.',
      },
      githubUrl: 'https://github.com/SelOz34/join-project',
      liveUrl: 'https://join.selim-ozbek.de',
      showLiveTest: true,
    },
  ];
}
