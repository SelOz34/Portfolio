import { afterNextRender, Component, DestroyRef, ElementRef, inject } from '@angular/core';
import { TranslatePipe } from '@ngx-translate/core';

@Component({
  selector: 'app-about',
  imports: [TranslatePipe],
  templateUrl: './about.html',
  styleUrl: './about.scss',
})
export class About {
  private readonly element = inject(ElementRef<HTMLElement>);
  private readonly destroyRef = inject(DestroyRef);

  protected readonly portraitPath = '/img/about/about-portrait-v2.webp';

  constructor() {
    afterNextRender(() => {
      const section = this.element.nativeElement.querySelector('.about');

      if (
        !section ||
        !('IntersectionObserver' in window) ||
        window.matchMedia('(prefers-reduced-motion: reduce)').matches
      ) {
        return;
      }

      section.classList.add('about--motion-ready');

      const observer = new IntersectionObserver(
        (entries) => {
          if (entries.some((entry) => entry.isIntersecting)) {
            section.classList.add('about--visible');
            observer.disconnect();
          }
        },
        {
          threshold: 0.1,
        },
      );

      observer.observe(section);
      this.destroyRef.onDestroy(() => observer.disconnect());
    });
  }
}
