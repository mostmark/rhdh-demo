import { Component, ChangeDetectionStrategy } from '@angular/core';
import { environment as env } from '../environments/environment';

@Component({
    selector: 'app-root',
    templateUrl: './app.component.html',
    styleUrls: ['./app.component.css'],
    changeDetection: ChangeDetectionStrategy.Eager,
    standalone: false
})
export class AppComponent {
  title=env.mapTitle
}
